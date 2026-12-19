"""
Central configuration for the Chainlit application (Settings singleton).

Loads secrets from Azure Key Vault with fallback to environment variables.
Resolves credentials for Azure AI Foundry, Cosmos DB, Azure Storage,
Chainlit and Application Insights.

IMPORTANT: This module must be imported BEFORE insights_logging, since
it injects APPLICATION_INSIGHTS_CONNECTION_STRING into os.environ and that
module reads it at module level at import time.
"""
from __future__ import annotations

import json
import logging
import os
from dataclasses import dataclass
from pathlib import Path
from typing import Any
from urllib.parse import quote

from dotenv import load_dotenv

from services.key_vault_service import KeyVaultService

# Loads the .env located at the root of WebAppAgentChatCu01/ (non-sensitive vars only;
# secrets are resolved from Key Vault in Settings._initialize()).
load_dotenv(Path(__file__).resolve().parent.parent.parent / ".env")

# Silence noisy SDKs before any call to Azure.
# It must be here (not in app.py) because Settings is initialized
# during import, before app.py runs its own setup.
logger_settings = logging.getLogger(__name__)

for _logger_name in (
    "azure",
    "azure.core",
    "azure.identity",
    "azure.cosmos",
    "azure.keyvault",
    "azure.monitor",
    "azure.ai",
    "opentelemetry",
    "openai",
    "httpx",
    "httpcore",
    "urllib3",
):
    logging.getLogger(_logger_name).setLevel(logging.WARNING)


@dataclass(frozen=True)
class UserCredential:
    """
    Credential of a user for password authentication.

    Attributes:
        password: Plain-text password (coming from USERS_JSON).
        locked: If True, the user cannot sign in.
    """

    password: str
    locked: bool = False


def _normalize_user_dict_key(raw_key: str) -> str:
    """Normalizes the user key (email) when loading USERS_JSON."""
    return str(raw_key).strip().lower()


def _parse_user_credential_entry(
    raw_value: Any,
) -> UserCredential | None:
    """
    Interprets a USERS_JSON value as a credential.

    Args:
        raw_value: String with the password, or dict with ``password`` and optional
            ``locked`` (boolean).

    Returns:
        ``UserCredential`` or None if the format is not recognizable.
    """
    if isinstance(raw_value, str):
        return UserCredential(password=raw_value, locked=False)
    if isinstance(raw_value, dict):
        password = raw_value.get("password")
        if not isinstance(password, str):
            return None
        locked = bool(raw_value.get("locked", False))
        return UserCredential(password=password, locked=locked)
    return None


def _warn_duplicate_user_key(key: str) -> None:
    """Logs a warning about a duplicate key after normalizing USERS_JSON."""
    logger_settings.warning(
        "Duplicate user key after normalizing USERS_JSON; "
        "it is overwritten with the last entry (%s...).",
        key[:3],
    )


def _credential_from_list_item(item: Any) -> tuple[str, UserCredential] | None:
    """
    Interprets an item of the list form of USERS_JSON.

    Returns:
        Pair ``(normalized_key, credential)`` or None if the item is not
        a valid object with string ``username`` and ``password``.
    """
    if not isinstance(item, dict):
        return None
    username = item.get("username")
    password = item.get("password")
    if not isinstance(username, str) or not isinstance(password, str):
        return None
    key = _normalize_user_dict_key(username)
    if not key:
        return None
    locked = bool(item.get("locked", False))
    return key, UserCredential(password=password, locked=locked)


def _load_users_from_list(data: list[Any]) -> dict[str, UserCredential]:
    """Builds the credentials map from the list format of USERS_JSON."""
    result: dict[str, UserCredential] = {}
    for item in data:
        parsed = _credential_from_list_item(item)
        if parsed is None:
            continue
        key, credential = parsed
        if key in result:
            _warn_duplicate_user_key(key)
        result[key] = credential
    return result


def _load_users_from_dict(data: dict[Any, Any]) -> dict[str, UserCredential]:
    """Builds the credentials map from the object format of USERS_JSON."""
    result: dict[str, UserCredential] = {}
    for key, value in data.items():
        normalized_key = _normalize_user_dict_key(str(key))
        if not normalized_key:
            continue
        credential = _parse_user_credential_entry(value)
        if credential is None:
            logger_settings.warning(
                "USERS_JSON entry ignored: invalid format for key %s.",
                normalized_key[:3] + "***",
            )
            continue
        if normalized_key in result:
            _warn_duplicate_user_key(normalized_key)
        result[normalized_key] = credential
    return result


def _load_users_credentials_from_json(raw: str) -> dict[str, UserCredential]:
    """
    Builds the credentials map from USERS_JSON.

    Accepts two formats:
      List  : [{"username": "email", "password": "secret", "locked": false}, ...]
      Object: {"email": "secret"} or {"email": {"password": "secret", "locked": false}}

    Duplicate keys after normalization (whitespace/case) log a
    warning; the last entry of the original JSON wins.
    """
    try:
        data = json.loads(raw)
    except json.JSONDecodeError:
        return {}

    if isinstance(data, list):
        return _load_users_from_list(data)
    if isinstance(data, dict):
        return _load_users_from_dict(data)
    return {}


class Settings:
    """
    Application configuration singleton.

    The first access to Settings() triggers _initialize(), which connects
    to Key Vault and resolves all secrets. Subsequent calls
    return the already built instance.
    """

    _instance = None

    def __new__(cls):
        if cls._instance is None:
            cls._instance = super(Settings, cls).__new__(cls)
            cls._instance._initialize()
        return cls._instance

    def _initialize(self):
        """
        Initializes all configuration attributes from Key Vault
        with fallback to environment variables.
        """
        self._kv = KeyVaultService()

        # ============================================================
        # AZURE AI FOUNDRY — Agent Service
        # ============================================================
        self.PROJECT_ENDPOINT = (
            self._kv.get_secret("azure-ai-foundry-project-endpoint")
            or os.environ.get("PROJECT_ENDPOINT")
        )
        self.AZURE_AI_FOUNDRY_ENDPOINT = (
            self._kv.get_secret("azure-ai-foundry-endpoint")
            or os.environ.get("AZURE_AI_FOUNDRY_ENDPOINT")
        )
        self.AGENT_NAME = os.environ.get("AGENT_NAME", "woodgrove-rag-agent-01")
        self.AGENT_VERSION = os.environ.get("AGENT_VERSION", "2")

        # ============================================================
        # POSTGRESQL — conversation history (Chainlit data layer)
        # ============================================================
        self.POSTGRES_DSN = self._build_postgres_dsn()

        # ============================================================
        # AZURE STORAGE — Chainlit attachments
        # ============================================================
        self.APP_AZURE_STORAGE_ACCOUNT = os.environ.get(
            "APP_AZURE_STORAGE_ACCOUNT"
        )
        self.BUCKET_NAME = os.environ.get("BUCKET_NAME", "website")
        self.APP_AZURE_STORAGE_ACCESS_KEY = (
            self._kv.get_secret("app-azure-storage-access-key")
            or os.environ.get("APP_AZURE_STORAGE_ACCESS_KEY")
        )
        # ============================================================
        # CHAINLIT — authentication
        # ============================================================
        self.CHAINLIT_AUTH_SECRET = os.environ.get("CHAINLIT_AUTH_SECRET")
        # Chainlit reads CHAINLIT_AUTH_SECRET directly from the environment (web app app setting)
        if self.CHAINLIT_AUTH_SECRET:
            os.environ["CHAINLIT_AUTH_SECRET"] = self.CHAINLIT_AUTH_SECRET

        # ============================================================
        # AZURE IDENTITY — service principal credentials
        # ============================================================
        self.AZURE_CLIENT_SECRET = (
            self._kv.get_secret("azure-client-secret")
            or os.environ.get("AZURE_CLIENT_SECRET")
        )
        # DefaultAzureCredential reads AZURE_CLIENT_SECRET from the environment.
        if self.AZURE_CLIENT_SECRET:
            os.environ["AZURE_CLIENT_SECRET"] = self.AZURE_CLIENT_SECRET

        # ============================================================
        # APPLICATION INSIGHTS — observability
        # ============================================================
        self.APPLICATION_INSIGHTS_CONNECTION_STRING = (
            self._kv.get_secret("app-insights-connection-string")
            or os.environ.get("APPLICATION_INSIGHTS_CONNECTION_STRING")
        )
        # insights_logging.py reads this variable at module level with
        # os.environ[]; it is injected here to guarantee availability.
        if self.APPLICATION_INSIGHTS_CONNECTION_STRING:
            os.environ["APPLICATION_INSIGHTS_CONNECTION_STRING"] = (
                self.APPLICATION_INSIGHTS_CONNECTION_STRING
            )

        # ============================================================
        # FEATURE CONTROL
        # ============================================================
        self.AUTH_ENABLED = (
            os.environ.get("AUTH_ENABLED", "false").strip().lower()
            in {"1", "true", "yes"}
        )

        # Step limit for the MCP approval loop
        self.MCP_MAX_STEPS = int(os.environ.get("MCP_MAX_STEPS", "8"))
        self.MAX_THREAD_TURNS = int(
            os.environ.get("MAX_THREAD_TURNS", "20")
        )
        self.MAX_USER_INPUT_CHARS = int(
            os.environ.get("MAX_USER_INPUT_CHARS", "12000")
        )
        self.RECENT_CONTEXT_MESSAGES = int(
            os.environ.get("RECENT_CONTEXT_MESSAGES", "8")
        )

        # ============================================================
        # ATTACHED DOCUMENTS — file extraction
        # ============================================================
        self.MAX_ATTACHMENT_PAGES = int(
            os.environ.get("MAX_ATTACHMENT_PAGES", "20")
        )
        self.MAX_ATTACHMENT_FILES = int(
            os.environ.get("MAX_ATTACHMENT_FILES", "1")
        )
        self.MAX_ATTACHMENT_CHARS = int(
            os.environ.get("MAX_ATTACHMENT_CHARS", "100000")
        )

        # ============================================================
        # AGENT TOOLS — FunctionsAgentToolsCU1
        # ============================================================
        self.AGENT_TOOLS_BASE_URL = os.environ.get("AGENT_TOOLS_BASE_URL", "")
        self.AGENT_TOOLS_FUNCTION_KEY = (
            self._kv.get_secret("agent-tools-function-key")
            or os.environ.get("AGENT_TOOLS_FUNCTION_KEY", "")
        )

    def _build_postgres_dsn(self) -> str | None:
        """
        Builds the ``postgresql://`` DSN for asyncpg from the
        separate ``postgres-host/user/password/db`` secrets (IAC_NEW),
        with fallback to the ``POSTGRES_HOST/USER/PASSWORD/DB`` environment variables.

        Returns:
            DSN ``postgresql://user:pass@host:5432/db`` or None if any
            component is missing.
        """
        host = self._kv.get_secret("postgres-host") or os.environ.get("POSTGRES_HOST")
        user = self._kv.get_secret("postgres-user") or os.environ.get("POSTGRES_USER")
        password = self._kv.get_secret("postgres-password") or os.environ.get(
            "POSTGRES_PASSWORD"
        )
        db = self._kv.get_secret("postgres-db") or os.environ.get("POSTGRES_DB")

        if not all([host, user, password, db]):
            return None

        return (
            f"postgresql://{quote(user, safe='')}:{quote(password, safe='')}"
            f"@{host}:5432/{db}"
        )

    def _get_required_setting(self, secret_name: str, env_var: str) -> str:
        """Gets a required setting from Key Vault or the environment."""
        value = self._kv.get_secret(secret_name) or os.environ.get(env_var)
        if value:
            return value

        raise ValueError(
            "Missing required configuration: "
            f"secret='{secret_name}' or env var '{env_var}'"
        )

    @property
    def users_credentials(self) -> dict[str, UserCredential]:
        """
        Credentials from USERS_JSON with normalized email keys.

        Legacy flat format::

            {"email@domain.com": "secret"}

        Extended format (optional lock)::

            {"email@domain.com": {"password": "secret", "locked": false}}

        Returns:
            Empty map if the variable is missing or the JSON is invalid.
        """
        raw = os.environ.get("USERS_JSON", "{}")
        return _load_users_credentials_from_json(raw)

    @property
    def users_config(self) -> dict[str, str]:
        """
        Compatibility: exposes only ``password`` per normalized user.

        Deprecated: prefer ``users_credentials`` for lock support.
        """
        return {k: v.password for k, v in self.users_credentials.items()}


settings = Settings()
