"""
Password authentication logic for the Chainlit callback.

Centralizes the normalization of the user email, reading credentials
and the HTTP errors exposed to the login form.
"""

from __future__ import annotations

import logging
import secrets

import chainlit as cl
from fastapi import HTTPException, status

from config.settings import UserCredential

logger = logging.getLogger("agent_service_woodgrove")

# Messages shown on the login screen (HTTPException detail).
_MSG_USER_NOT_FOUND = (
    "We could not find an account with that email. "
    "Check that it is spelled correctly or request access from the administrator."
)
_MSG_INVALID_PASSWORD = (
    "The password is incorrect. Try again or reset it if applicable."
)
_MSG_USER_LOCKED = (
    "Your account is disabled. Contact the system administrator."
)
_MSG_SERVER_ERROR = (
    "We could not validate your access due to a server error. "
    "Please try again later."
)


def normalize_login_username(username: str) -> str:
    """
    Normalizes the user identifier for login (email).

    Strips leading and trailing whitespace and converts to lowercase so that
    it matches the normalized USERS_JSON keys.

    Args:
        username: Value captured in the login form.

    Returns:
        Normalized email or username. It may be empty if it only contained whitespace.
    """
    if username is None:
        return ""
    return str(username).strip().lower()


def authenticate_with_user_store(
    username: str,
    password: str,
    users: dict[str, UserCredential],
) -> cl.User:
    """
    Validates credentials against the in-memory store (USERS_JSON).

    Args:
        username: User as received from the form (normalized here).
        password: Plain-text password (compared securely).
        users: Map of normalized email → credential.

    Returns:
        ``cl.User`` instance for the Chainlit session.

    Raises:
        HTTPException: 401 if the user or password does not match, 403 if locked,
            500 on an unexpected failure during validation.
    """
    try:
        normalized = normalize_login_username(username)
        if not normalized:
            logger.info(
                "Login attempt with an empty username after normalization.",
                extra={"auth_result": "user_not_found"},
            )
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail=_MSG_USER_NOT_FOUND,
            )

        credential = users.get(normalized)
        if credential is None:
            logger.info(
                "Login attempt with an unregistered email.",
                extra={
                    "auth_result": "user_not_found",
                    "user_hint": normalized[:3] + "***",
                },
            )
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail=_MSG_USER_NOT_FOUND,
            )

        if credential.locked:
            logger.warning(
                "Login attempt with a locked account.",
                extra={"auth_result": "user_locked", "user_hint": normalized[:3] + "***"},
            )
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=_MSG_USER_LOCKED,
            )

        if not secrets.compare_digest(credential.password, password):
            logger.info(
                "Login attempt with an incorrect password.",
                extra={
                    "auth_result": "invalid_password",
                    "user_hint": normalized[:3] + "***",
                },
            )
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail=_MSG_INVALID_PASSWORD,
            )

        return cl.User(
            identifier=normalized,
            metadata={"role": "user", "provider": "credentials"},
        )
    except HTTPException:
        raise
    except Exception:
        logger.exception(
            "Unexpected error in authenticate_with_user_store.",
            extra={"auth_result": "server_error"},
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=_MSG_SERVER_ERROR,
        ) from None
