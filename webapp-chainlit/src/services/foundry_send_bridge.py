"""
Sending messages to the Foundry agent with a context-window retry.

Encapsulates ``asyncio.to_thread`` and the handling of ``ContextWindowExceededError``.
"""

from __future__ import annotations

import asyncio
import logging
from collections.abc import Awaitable, Callable
from typing import Any

from services.foundry_service import ContextWindowExceededError


async def send_message_with_context_window_fallback(
    user_input: str,
    last_response_id: str | None,
    recent_context: list[dict[str, str]],
    partial_context_used: bool,
    attached_documents: list[dict[str, Any]],
    turn_count: int,
    *,
    send_message: Callable[..., tuple[str, str]],
    get_refreshed_context: Callable[[], Awaitable[list[dict[str, str]]]],
    logger_instance: logging.Logger,
) -> tuple[str, str, bool, bool]:
    """
    Invokes the Foundry service and retries without context if the window is exceeded.

    Returns:
        (response_text, new_response_id, partial_context_used_out,
        retried_context_reset).
    """
    try:
        response_text, new_response_id = await asyncio.to_thread(
            send_message,
            user_input,
            last_response_id,
            recent_context if partial_context_used else None,
            attached_documents if attached_documents else None,
        )
        return response_text, new_response_id, partial_context_used, False
    except ContextWindowExceededError:
        logger_instance.warning(
            "Context window exceeded; resetting the thread context.",
            extra={"thread_turn_count": turn_count},
        )
        refreshed_context = await get_refreshed_context()
        if refreshed_context:
            response_text, new_response_id = await asyncio.to_thread(
                send_message,
                user_input,
                None,
                refreshed_context,
                attached_documents if attached_documents else None,
            )
            return response_text, new_response_id, True, True

        response_text, new_response_id = await asyncio.to_thread(
            send_message,
            user_input,
            None,
            None,
            attached_documents if attached_documents else None,
        )
        return response_text, new_response_id, False, True
