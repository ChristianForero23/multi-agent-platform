"""
Orchestration of a user → agent chat turn (no UI dependencies).

Centralizes the user → agent turn (after validating length in ``app``)
and the attachment feedback texts; keeps ``app.py`` as a thin layer.
"""

from __future__ import annotations

from collections.abc import Awaitable, Callable
from typing import Any

from services.message_response_formatting import build_reply_with_context_reset_notice


def user_input_length_error(text: str, max_chars: int) -> str | None:
    """
    Validates the length of the user's message.

    Args:
        text: Raw message content.
        max_chars: Maximum number of characters allowed (after strip).

    Returns:
        Error text for the user, or ``None`` if it is valid.
    """
    stripped = text.strip()
    if len(stripped) > max_chars:
        return (
            "Your message is too long to send safely "
            "to the model. Shorten the text or split it into "
            "several smaller messages."
        )
    return None


async def run_agent_message_turn(
    *,
    user_input: str,
    last_response_id: str | None,
    turn_count: int,
    attached_documents: list[dict[str, Any]],
    recent_context_messages: int,
    resolve_conversation_state: Callable[
        [int, str, str | None],
        Awaitable[
            tuple[
                bool,
                bool,
                int,
                str | None,
                list[dict[str, str]],
            ],
        ],
    ],
    send_with_context_fallback: Callable[
        ...,
        Awaitable[tuple[str, str, bool, bool]],
    ],
) -> tuple[str, str, int, bool, bool]:
    """
    Runs the logic of a user message against the agent.

    Args:
        user_input: Text sent by the user.
        last_response_id: Previous response identifier (Foundry).
        turn_count: Turn counter for the session.
        attached_documents: Already extracted documents (metadata + text).
        recent_context_messages: Size of the recent window (for notices).
        resolve_conversation_state: Coroutine that computes the context reset.
        send_with_context_fallback: Coroutine that sends to the agent with retries.

    Returns:
        ``(final_text, new_response_id, new_turn_count, context_reset,
        partial_context_used)``.
    """
    text = user_input.strip()
    (
        context_reset,
        partial_context_used,
        turn_after_resolve,
        last_rid,
        recent_context,
    ) = await resolve_conversation_state(turn_count, text, last_response_id)

    (
        response_text,
        new_response_id,
        partial_context_used,
        retried_context_reset,
    ) = await send_with_context_fallback(
        user_input=text,
        last_response_id=last_rid,
        recent_context=recent_context,
        partial_context_used=partial_context_used,
        attached_documents=attached_documents,
        turn_count=turn_after_resolve,
    )
    merged_reset = context_reset or retried_context_reset
    new_turn_count = turn_after_resolve + 1
    final_text = build_reply_with_context_reset_notice(
        context_reset=merged_reset,
        partial_context_used=partial_context_used,
        recent_context_messages=recent_context_messages,
        response_text=response_text,
    )
    return (
        final_text,
        new_response_id,
        new_turn_count,
        merged_reset,
        partial_context_used,
    )


def attachment_limit_notice_message(*, kept_filename: str) -> str:
    """
    Builds the notice shown when there are more attachments than allowed.

    Args:
        kept_filename: Name of the file that is kept.

    Returns:
        Markdown ready to show to the user.
    """
    return (
        f"⚠️ Only **1 file per message** is processed. "
        f"Only this file will be processed: **{kept_filename}**."
    )


def attachment_processed_confirmation_message(
    *,
    filename: str,
    page_count: int,
    char_count: int,
) -> str:
    """Confirmation message after extracting a document."""
    return (
        f"✓ Document processed: **{filename}**\n"
        f"  {page_count} pages, "
        f"{char_count} characters"
    )


def attachment_extraction_error_message(*, filename: str, detail: str) -> str:
    """Extraction error message (known error)."""
    return f"⚠️ Error processing {filename}: {detail}"


def attachment_unexpected_error_message(*, filename: str) -> str:
    """Generic message for an unexpected attachment failure."""
    return f"⚠️ Unexpected error processing {filename}"
