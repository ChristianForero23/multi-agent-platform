"""
Service to read secrets from Azure Key Vault.

Uses DefaultAzureCredential for authentication. If KEY_VAULT_URL
is not configured, the client stays uninitialized and get_secret returns
None (useful for local development without Key Vault).
"""
import logging
import os
from typing import Optional

from azure.core.exceptions import ResourceNotFoundError
from azure.identity import DefaultAzureCredential
from azure.keyvault.secrets import SecretClient

logger = logging.getLogger(__name__)


class KeyVaultService:
    """Azure Key Vault client to retrieve application secrets."""

    def __init__(self, key_vault_url: str = None):
        """
        Initializes the Key Vault service.

        Args:
            key_vault_url: Vault URL. If not passed, the
                KEY_VAULT_URL environment variable is used.
        """
        self.key_vault_url = key_vault_url or os.environ.get(
            "KEY_VAULT_URL"
        )
        if not self.key_vault_url:
            logger.warning(
                "KEY_VAULT_URL not configured. KeyVaultService will not be able to "
                "retrieve secrets from Azure Key Vault."
            )
            self.client = None
            return

        self.credential = DefaultAzureCredential()
        self.client = SecretClient(
            vault_url=self.key_vault_url, credential=self.credential
        )

    def get_secret(self, secret_name: str) -> Optional[str]:
        """
        Gets a secret from Key Vault by name.

        Args:
            secret_name: Name of the secret in the vault (kebab-case).

        Returns:
            Secret value as a string, or None if it fails or the client
            is not initialized.
        """
        if not self.client:
            logger.debug(
                "KeyVaultService: client not initialized, "
                "returning None for '%s'.",
                secret_name,
            )
            return None

        try:
            secret = self.client.get_secret(secret_name)
            return secret.value
        except ResourceNotFoundError:
            logger.debug(
                "Secret '%s' does not exist in Key Vault. The environment fallback will be used if available.",
                secret_name,
            )
            return None
        except Exception as e:
            logger.error(
                "Error getting secret '%s' from Key Vault: %s",
                secret_name,
                e,
            )
            return None
