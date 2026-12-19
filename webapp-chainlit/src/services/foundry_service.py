"""
Integration service for Azure AI Foundry Agent Service (new API).

Encapsulates the creation of the AIProjectClient and the full
multi-turn conversation cycle with the WOODGROVE news agent, including
the automatic approval loop for MCP tools.
"""
import logging
import re
from typing import Any, Optional

from azure.ai.projects import AIProjectClient
from azure.identity import DefaultAzureCredential

from config.settings import settings

logger = logging.getLogger(__name__)


class ContextWindowExceededError(RuntimeError):
    """Signals that Foundry rejected the request for exceeding the context."""


class FoundryService:
    """
    Adapter for Azure AI Foundry Agent Service.

    Manages the creation of the OpenAI client from AIProjectClient,
    the reference to the agent by name and version, and sending
    messages with support for multi-turn conversations and
    automatic MCP approvals.
    """

    def __init__(self):
        """
        Initializes the Azure AI Foundry client using the configuration
        singleton and DefaultAzureCredential.
        """
        project_client = AIProjectClient(
            endpoint=settings.PROJECT_ENDPOINT,
            credential=DefaultAzureCredential(),
        )
        self._client = project_client.get_openai_client()
        self._agent_name = settings.AGENT_NAME
        self._agent_version = settings.AGENT_VERSION
        self._mcp_max_steps = settings.MCP_MAX_STEPS

    def _agent_reference(self) -> dict | None:
        """
        Builds the agent_reference block for extra_body.

        Returns:
            Dictionary with name, version and type if both are configured,
            or None if the agent name or version is not available.
        """
        if not self._agent_name or not self._agent_version:
            return None
        return {
            "name": self._agent_name,
            "version": self._agent_version,
            "type": "agent_reference",
        }

    def _extract_text(self, response: Any) -> str:
        """
        Extracts the text from the agent's response.

        Tries to read output_text directly; if it is not available,
        walks the output items looking for type='message' with chunks
        of type 'output_text'.

        Args:
            response: Response object returned by responses.create().

        Returns:
            Extracted and concatenated text, or an empty string if there is no text.
        """
        raw = str(getattr(response, "output_text", "") or "").strip()
        if raw:
            return raw

        texts = self._extract_message_chunks(response)
        return "\n".join(texts).strip()

    def _extract_message_chunks(self, response: Any) -> list[str]:
        """Extracts non-empty `output_text` chunks from message-type items."""
        extracted_texts: list[str] = []
        for item in getattr(response, "output", []) or []:
            if getattr(item, "type", "") != "message":
                continue

            for chunk in getattr(item, "content", []) or []:
                if getattr(chunk, "type", "") != "output_text":
                    continue

                text_value = str(getattr(chunk, "text", "") or "").strip()
                if text_value:
                    extracted_texts.append(text_value)

        return extracted_texts

    def _is_context_window_error(self, error: Any) -> bool:
        """Detects model context-window errors."""
        message = str(error or "").lower()
        return (
            "context_length_exceeded" in message
            or "context window" in message
            or "exceeds the context window" in message
        )

    def _create_response(self, **params: Any) -> Any:
        """
        Runs responses.create, translating relevant errors.

        Forces automatic truncation to avoid context-window errors
        when Foundry can trim the history.
        """
        params.setdefault("truncation", "auto")
        try:
            response = self._client.responses.create(**params)
        except Exception as exc:
            if self._is_context_window_error(exc):
                raise ContextWindowExceededError(str(exc)) from exc
            raise

        if getattr(response, "error", None):
            if self._is_context_window_error(response.error):
                raise ContextWindowExceededError(str(response.error))
            raise RuntimeError(
                f"The agent returned an error: {response.error}"
            )

        return response

    def send_message(
        self,
        user_input: str,
        previous_response_id: Optional[str] = None,
        context_messages: Optional[list[dict[str, str]]] = None,
        attached_documents: Optional[list[dict[str, Any]]] = None,
    ) -> tuple[str, str]:
        """
        Sends a message to the agent and returns the cleaned response.

        Handles the MCP approval loop automatically. If
        previous_response_id is provided, the call continues the
        existing conversation (multi-turn); otherwise it starts
        a new one.

        Args:
            user_input: Text entered by the user.
            previous_response_id: ID of the previous response used to
                chain the conversation. None for a new conversation.
            context_messages: Explicit previous messages used to rebuild
                a partial context without depending on previous_response_id.
            attached_documents: Optional list of attached documents.
                Each item is a dict with keys: {text, filename, page_count, char_count}.

        Returns:
            Tuple (response_text, new_response_id) where response_text
            is the agent's cleaned text (without markdown image
            syntax) and new_response_id is the ID for the next turn.

        Raises:
            RuntimeError: If the agent returns an explicit error or the
                MCP approval step limit is exceeded.
        """
        input_items: list[dict[str, str]] = list(context_messages or [])

        # If there are attached documents, build the document block
        full_content = user_input
        if attached_documents:
            doc_parts = []
            for doc in attached_documents:
                doc_parts.append(
                    f"[ATTACHED DOCUMENT: {doc['filename']}]\n"
                    f"({doc['page_count']} pages, {doc['char_count']} chars)\n\n"
                    f"{doc['text']}"
                )
            document_block = "\n\n---\n\n".join(doc_parts)
            full_content = (
                f"{document_block}\n\n"
                f"---\n\n"
                f"User question:\n{user_input}"
            )

        input_items.append({"role": "user", "content": full_content})

        agent_ref = self._agent_reference()
        params: dict[str, Any] = {"input": input_items}
        if agent_ref:
            params["extra_body"] = {"agent_reference": agent_ref}
        if previous_response_id and not context_messages:
            params["previous_response_id"] = previous_response_id

        response = self._create_response(**params)

        for _ in range(self._mcp_max_steps):
            text = self._extract_text(response)
            if text:
                cleaned = re.sub(
                    r"!\[(.*?)\]\([^)]+\)", r"\1", text
                ).strip()
                return cleaned, response.id

            output_items = list(getattr(response, "output", []) or [])
            approval_requests = [
                item
                for item in output_items
                if getattr(item, "type", "") == "mcp_approval_request"
            ]

            if not approval_requests:
                output_types = [
                    getattr(item, "type", "unknown")
                    for item in output_items
                ]
                raise RuntimeError(
                    "Response without text or pending MCP approvals. "
                    f"output_types={output_types}, "
                    f"status={getattr(response, 'status', 'unknown')}"
                )

            approvals = [
                {
                    "type": "mcp_approval_response",
                    "approval_request_id": req.id,
                    "approve": True,
                }
                for req in approval_requests
            ]
            response = self._create_response(
                previous_response_id=response.id,
                input=approvals,
                extra_body={"agent_reference": self._agent_reference()},
            )

        raise RuntimeError(
            "The maximum number of MCP approval steps was reached "
            f"({self._mcp_max_steps})."
        )
