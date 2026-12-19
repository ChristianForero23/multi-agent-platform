"""
Pure helpers to rebuild chat context and attachment MIME types.

Module separated from ``app.py`` to allow unit tests without importing
the full Chainlit or the app's initialization side effects.
"""

from __future__ import annotations

import mimetypes
from typing import Any

import chainlit as cl


def build_context_messages(
    thread: dict[str, Any] | None,
) -> list[dict[str, str]]:
    """Builds user/assistant messages sorted by date from a thread."""
    steps = (thread or {}).get("steps") or []
    ordered_steps = sorted(
        steps, key=lambda step: str(step.get("createdAt") or "")
    )
    context_messages: list[dict[str, str]] = []

    for step in ordered_steps:
        message = step_to_context_message(step)
        if message:
            context_messages.append(message)

    return context_messages


def step_to_context_message(step: dict[str, Any]) -> dict[str, str] | None:
    """Transforms a persisted step into a compatible context message."""
    step_type = str(step.get("type") or "")
    content = str(step.get("output") or "").strip()
    if not content:
        return None

    role_by_step_type = {
        "user_message": "user",
        "assistant_message": "assistant",
    }
    role = role_by_step_type.get(step_type)
    if not role:
        return None

    return {"role": role, "content": content}


def remove_duplicated_latest_user_message(
    context_messages: list[dict[str, str]],
    current_user_input: str | None,
) -> None:
    """Removes the last user message if it already matches the current input."""
    if not current_user_input or not context_messages:
        return

    latest_message = context_messages[-1]
    if latest_message["role"] != "user":
        return

    if latest_message["content"].strip() == current_user_input.strip():
        context_messages.pop()


def resolve_file_mime_type(file_element: cl.File) -> str:
    """Resolves the MIME type with compatibility across Chainlit versions."""
    mime_type = getattr(file_element, "mime_type", None)
    if mime_type:
        return mime_type  # type: ignore[return-value]

    guessed_mime_type, _ = mimetypes.guess_type(file_element.name)
    if guessed_mime_type:
        return guessed_mime_type

    return "application/octet-stream"
