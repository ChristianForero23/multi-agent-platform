"""
Chainlit application for the WOODGROVE news agent.

Main chat handler. Initializes configuration from Key Vault,
sets up observability and registers the Chainlit handlers for session
start and messages.

IMPORT ORDER: config.settings must be imported first to guarantee
that APPLICATION_INSIGHTS_CONNECTION_STRING is in os.environ before
insights_logging reads it on import.
"""
import logging
from typing import Any

# CRITICAL: first import — injects secrets into os.environ before
# insights_logging reads them at module level.
from config.settings import settings  # noqa: E402

# OTel setup BEFORE importing Chainlit to guarantee that our
# providers are registered first (Chainlit may initialize its own
# on import, which would prevent registering the Azure Monitor exporters).
from opentelemetry.trace import get_tracer

from insights_logging import set_up_logging, set_up_metrics, set_up_tracing

set_up_logging()
set_up_tracing()
set_up_metrics()
tracer = get_tracer(__name__)
logger = logging.getLogger("agent_service_WOODGROVE")

import aiofiles
import chainlit as cl
import chainlit.data as cl_data

# Chainlit 2.9.6 + FastAPI 0.115+ compatibility: OAuth2PasswordBearerWithCookie
# extends SecurityBase without setting self.model, which FastAPI requires to
# generate the OpenAPI schema (get_openapi_security_definitions, line 90).
# We patch the singleton instance created when chainlit.auth is imported.
try:
    from typing import Any, cast
    from fastapi.security.oauth2 import OAuthFlowsModel, OAuth2Model
    from chainlit.auth import reuseable_oauth  # noqa: E402

    if not hasattr(reuseable_oauth, "model"):
        _oauth_flows = OAuthFlowsModel(
            password=cast(Any, {"tokenUrl": "/login", "scopes": {}})
        )
        reuseable_oauth.model = OAuth2Model(flows=_oauth_flows)
except Exception:
    pass
from chainlit.types import ThreadDict

from services.postgres_data_layer import PostgresDataLayer
from services.foundry_service import FoundryService
from services.chat_context_helpers import (
    build_context_messages as _build_context_messages,
    remove_duplicated_latest_user_message as _remove_duplicated_latest_user_message,
    resolve_file_mime_type as _resolve_file_mime_type,
)
from services.chat_message_pipeline import (
    attachment_extraction_error_message,
    attachment_limit_notice_message,
    attachment_processed_confirmation_message,
    attachment_unexpected_error_message,
    run_agent_message_turn,
    user_input_length_error,
)
from services.conversation_state import resolve_conversation_state_after_turns
from services.document_extractor_service import (
    DocumentExtractorService,
    DocumentExtractionError,
)
from services.foundry_send_bridge import send_message_with_context_window_fallback
from services.password_auth_service import authenticate_with_user_store

# Silence the Chainlit logger (the Azure SDKs are already silenced in settings.py).
logging.getLogger("chainlit").setLevel(logging.WARNING)

# --- PostgreSQL Data Layer ---
if settings.POSTGRES_DSN:
    cl_data._data_layer = PostgresDataLayer(
        connection_string=settings.POSTGRES_DSN,
    )
    logger.info("PostgreSQL Data Layer configured.")
else:
    logger.warning(
        "POSTGRES_DSN not configured: "
        "conversations will not be persisted."
    )

# --- Foundry Service ---
foundry_service: FoundryService | None = None
if settings.PROJECT_ENDPOINT:
    foundry_service = FoundryService()
    logger.info("FoundryService initialized.")
else:
    logger.warning(
        "PROJECT_ENDPOINT not configured: the agent will not be available."
    )

# --- Document Extractor Service ---
document_extractor = DocumentExtractorService.from_settings(settings)


async def _update_thread_metadata(metadata: dict) -> None:
    """Updates the current thread's metadata without losing previous values."""
    data_layer = getattr(cl_data, "_data_layer", None)
    thread_id = getattr(cl.context.session, "thread_id", None)

    if not data_layer or not thread_id:
        return

    thread = await data_layer.get_thread(thread_id)
    current_metadata = dict(thread.get("metadata") or {}) if thread else {}
    current_metadata.update(metadata)
    await data_layer.update_thread(thread_id=thread_id, metadata=current_metadata)


async def _get_recent_context_messages(
    limit: int,
    current_user_input: str | None = None,
) -> list[dict[str, str]]:
    """Rebuilds a queue of the thread's latest persisted messages."""
    if limit <= 0:
        return []

    data_layer = getattr(cl_data, "_data_layer", None)
    thread_id = getattr(cl.context.session, "thread_id", None)

    if not data_layer or not thread_id:
        return []

    thread = await data_layer.get_thread(thread_id)
    context_messages = _build_context_messages(thread)
    _remove_duplicated_latest_user_message(context_messages, current_user_input)

    return context_messages[-limit:]


async def _extract_attached_documents(message: cl.Message) -> list[dict[str, Any]]:
    """
    Extracts text from the files attached to the message.

    Args:
        message: Chainlit message with possible attachments.

    Returns:
        List of dicts with text, filename, page_count, char_count.
        Returns an empty list if there are no files or if there are errors.
    """
    extracted = []

    if not message.elements:
        return extracted

    # Keep only File elements
    files = [el for el in message.elements if isinstance(el, cl.File)]

    if not files:
        return extracted

    # Take only the first file if more than one arrives (e.g. multiple drag & drop)
    if len(files) > settings.MAX_ATTACHMENT_FILES:
        await cl.Message(
            content=attachment_limit_notice_message(
                kept_filename=files[0].name,
            ),
            author="system",
        ).send()
        files = files[: settings.MAX_ATTACHMENT_FILES]

    for file_element in files:
        try:
            if not file_element.path:
                logger.warning(f"File without a local path, ignored: {file_element.name}")
                continue

            # Read the file content
            async with aiofiles.open(file_element.path, "rb") as file_handle:
                file_bytes = await file_handle.read()

            # Extract text using the service
            doc_info = document_extractor.extract(
                file_bytes,
                _resolve_file_mime_type(file_element),
                file_element.name,
            )
            extracted.append(doc_info)

            # Show confirmation
            await cl.Message(
                content=attachment_processed_confirmation_message(
                    filename=str(doc_info["filename"]),
                    page_count=int(doc_info["page_count"]),
                    char_count=int(doc_info["char_count"]),
                ),
                author="system",
            ).send()

        except DocumentExtractionError as e:
            # Show the error to the user
            await cl.Message(
                content=attachment_extraction_error_message(
                    filename=file_element.name,
                    detail=str(e),
                ),
                author="system",
            ).send()
            logger.warning(f"Document extraction error: {str(e)}")
        except Exception as e:
            # Unexpected error
            await cl.Message(
                content=attachment_unexpected_error_message(
                    filename=file_element.name,
                ),
                author="system",
            ).send()
            logger.exception(f"Unexpected error extracting document: {str(e)}")

    return extracted


async def _resolve_conversation_state(
    turn_count: int,
    user_input: str,
    last_response_id: str | None,
) -> tuple[bool, bool, int, str | None, list[dict[str, str]]]:
    """Resolves the conversation state to decide whether to trim the context."""
    return await resolve_conversation_state_after_turns(
        turn_count,
        settings.MAX_THREAD_TURNS,
        user_input,
        last_response_id,
        settings.RECENT_CONTEXT_MESSAGES,
        _get_recent_context_messages,
    )


async def _send_message_with_context_fallback(
    user_input: str,
    last_response_id: str | None,
    recent_context: list[dict[str, str]],
    partial_context_used: bool,
    attached_documents: list[dict[str, Any]],
    turn_count: int,
) -> tuple[str, str, bool, bool]:
    """Sends the message to the agent and applies the context-window fallback."""

    async def _refreshed() -> list[dict[str, str]]:
        return await _get_recent_context_messages(
            settings.RECENT_CONTEXT_MESSAGES,
            user_input,
        )

    if foundry_service is None:
        raise RuntimeError(
            "The agent is not available yet: PROJECT_ENDPOINT is not configured."
        )

    return await send_message_with_context_window_fallback(
        user_input,
        last_response_id,
        recent_context,
        partial_context_used,
        attached_documents,
        turn_count,
        send_message=foundry_service.send_message,
        get_refreshed_context=_refreshed,
        logger_instance=logger,
    )


# --- Authentication ---
if settings.AUTH_ENABLED:

    @cl.password_auth_callback
    async def auth_callback(username: str, password: str):
        """
        Multi-user authentication callback backed by USERS_JSON.

        User keys are normalized (whitespace and case). Specific
        errors are reported via HTTPException to show clear
        messages in the login UI.

        Raises:
            HTTPException: Delegated from ``authenticate_with_user_store``.
        """
        return authenticate_with_user_store(
            username, password, settings.users_credentials
        )


# --- Chat start ---
@cl.on_chat_start
async def on_chat_start():
    """Initializes the user session at the start of each conversation."""
    with tracer.start_as_current_span("chat_start"):
        session = getattr(cl.context, "session", None)
        thread_id = getattr(session, "thread_id", None)
        session_id = getattr(session, "id", None)
        cl.user_session.set("last_response_id", None)
        cl.user_session.set("turn_count", 0)
        await _update_thread_metadata(
            {"last_response_id": None, "turn_count": 0}
        )
        logger.info(
            "New chat session started.",
            extra={"thread_id": thread_id, "session_id": session_id},
        )


@cl.on_chat_resume
async def on_chat_resume(thread: ThreadDict):
    """Restores the context needed to continue a previous chat."""
    with tracer.start_as_current_span("chat_resume"):
        metadata = thread.get("metadata") or {}
        cl.user_session.set("last_response_id", metadata.get("last_response_id"))
        cl.user_session.set("turn_count", int(metadata.get("turn_count") or 0))
        logger.info(
            "Chat session resumed.",
            extra={"thread_id": thread.get("id")},
        )


# --- Message handling ---
@cl.on_message
async def on_message(message: cl.Message):
    """
    Processes each user message and sends the agent's response.

    Manages the multi-turn conversation using previous_response_id
    from the Azure AI Foundry Agent Service API. The call to the
    Foundry service (synchronous) runs in a separate thread so as not to
    block the Chainlit event loop.
    """
    last_response_id: str | None = cl.user_session.get("last_response_id")
    turn_count: int = int(cl.user_session.get("turn_count") or 0)

    with tracer.start_as_current_span("run_agent") as span:
        try:
            # Extract attached documents
            attached_documents = await _extract_attached_documents(message)

            length_err = user_input_length_error(
                message.content,
                settings.MAX_USER_INPUT_CHARS,
            )
            if length_err:
                await cl.Message(content=length_err).send()
                return

            msg = await cl.Message(
                content="Processing...", author="agent"
            ).send()

            span.add_event("mensaje_enviado_a_agente")

            (
                final_text,
                new_response_id,
                new_turn_count,
                _,
                _,
            ) = await run_agent_message_turn(
                user_input=message.content,
                last_response_id=last_response_id,
                turn_count=turn_count,
                attached_documents=attached_documents,
                recent_context_messages=settings.RECENT_CONTEXT_MESSAGES,
                resolve_conversation_state=_resolve_conversation_state,
                send_with_context_fallback=_send_message_with_context_fallback,
            )

            cl.user_session.set("last_response_id", new_response_id)
            cl.user_session.set("turn_count", new_turn_count)
            await _update_thread_metadata(
                {
                    "last_response_id": new_response_id,
                    "turn_count": new_turn_count,
                }
            )

            msg.content = final_text
            await msg.update()

            span.set_attribute("azureml.success", True)
            span.add_event("respuesta_entregada")
            logger.info(
                "on_message execution finished.",
                extra={"response_id": new_response_id},
            )

        except Exception as e:
            logger.exception("Error while processing the message.")
            span.set_attribute("error", True)
            await cl.Message(content=f"Error: {str(e)}").send()
