"""
Formatting of user responses when the chat context is reset.
"""

from __future__ import annotations

import re


def clean_internal_citations(text: str) -> str:
    """
    Removes internal technical retrieval references before rendering
    the response to the end user.

    Removed examples:
    - 【5:5†source】
    - 【11:4†source】
    - 【5:0†search result】
    - :contentReference[oaicite:2]{index=2}

    Does not remove human citations or public URLs.
    """
    if not text:
        return text

    cleaned = text

    cleaned = re.sub(r"【[^】]*†[^】]*】", "", cleaned)

    cleaned = re.sub(
        r"【[^】]*(source|filecite|search\s+result|turn|chunk|result)[^】]*】",
        "",
        cleaned,
        flags=re.IGNORECASE,
    )

    cleaned = re.sub(
        r":contentReference\[oaicite:\d+\]\{index=\d+\}",
        "",
        cleaned,
    )

    cleaned = re.sub(r"[ \t]{2,}", " ", cleaned)
    cleaned = re.sub(r"\s+([.,;:])", r"\1", cleaned)
    cleaned = "\n".join(line.rstrip() for line in cleaned.splitlines())
    cleaned = re.sub(r"\n{3,}", "\n\n", cleaned)

    return cleaned.strip()


def build_reply_with_context_reset_notice(
    *,
    context_reset: bool,
    partial_context_used: bool,
    recent_context_messages: int,
    response_text: str,
) -> str:
    """
    Prepends a notice if the thread context was trimmed or reset.

    Args:
        context_reset: Whether the context was reset due to the turn policy.
        partial_context_used: Whether recovered recent messages were used.
        recent_context_messages: Configured number of recent messages.
        response_text: Text returned by the model.

    Returns:
        Final text to show to the user.
    """
    response_text = clean_internal_citations(response_text)
    if not context_reset:
        return response_text
    if partial_context_used:
        return (
            "Note: I trimmed the chat context and continued from "
            f"the last {recent_context_messages} messages.\n\n"
            f"{response_text}"
        )
    return (
        "Note: I reset the accumulated context of this chat to "
        "avoid exceeding the model's context window.\n\n"
        f"{response_text}"
    )
