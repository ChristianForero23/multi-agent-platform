"""
Conversation state logic (turn limit and recent context).

Separated from ``app.py`` for unit testing without loading the full Chainlit.
"""

from __future__ import annotations

from collections.abc import Awaitable, Callable


async def resolve_conversation_state_after_turns(
    turn_count: int,
    max_thread_turns: int,
    user_input: str,
    last_response_id: str | None,
    recent_limit: int,
    fetch_recent_context: Callable[
        [int, str | None],
        Awaitable[list[dict[str, str]]],
    ],
) -> tuple[bool, bool, int, str | None, list[dict[str, str]]]:
    """
    Determines whether the context must be reset because the thread has too many turns.

    Args:
        turn_count: Turn counter persisted in the session.
        max_thread_turns: Threshold before forcing a reload of the recent context.
        user_input: Current user text (to deduplicate in fetch).
        last_response_id: Previous agent response identifier.
        recent_limit: How many recent messages to rebuild from Cosmos.
        fetch_recent_context: Coroutine that delegates to the data layer.

    Returns:
        Tuple ``(context_reset, partial_context_used, turn_count,
        last_response_id, recent_context)``.
    """
    context_reset = False
    partial_context_used = False
    recent_context: list[dict[str, str]] = []

    if turn_count < max_thread_turns:
        return (
            context_reset,
            partial_context_used,
            turn_count,
            last_response_id,
            recent_context,
        )

    recent_context = await fetch_recent_context(recent_limit, user_input)
    return (
        True,
        bool(recent_context),
        0,
        None,
        recent_context,
    )
