"""
Bootstrap script for the Azure AI Foundry agent.

Creates or updates the WOODGROVE news agent in the AI Foundry project,
configuring:
  1. The Azure AI Search tool with the project connection created by IaC.
  2. The FunctionAgentToolsCu01 OpenAPI tool (9 RAG tools over
     newsrag-index-v1) if AGENT_TOOLS_BASE_URL is provided.

Idempotent: if the agent already exists it is updated; otherwise it is created.

The OpenAPI specification is imported from
``FunctionAgentToolsCu01/src/openapi_schema.py`` (single source) using importlib,
without adding the Function's runtime dependencies to the agent's sys.path.

RECOMMENDED EXECUTION ORDER:
  1. IaC phase          : az deployment sub create ... (infra + project connection)
  2. Index phase        : python indexing/scripts/bootstrap_search_index.py
  3. Agent phase        : bash deploy_agent.sh                 ← invokes this script
  4. Data phase         : indexing pipeline (Azure Functions)

REQUIRED CONFIGURATION (via .env or environment variables):
  KEY_VAULT_URL                        Key Vault URL (optional if env vars are used)
  PROJECT_ENDPOINT                     Foundry project endpoint.
                                       Format: https://<hub>.cognitiveservices.azure.com/api/projects/<proj>
  AGENT_NAME                           Agent name in the Foundry project
  MODEL_DEPLOYMENT_NAME                Model deployment name for the agent
  FOUNDRY_SEARCH_CONNECTION_ID         ARM resource ID of the Foundry→Search project connection
  AZURE_SEARCH_INDEX_NAME              Azure AI Search index name

OPTIONAL CONFIGURATION:
  AGENT_PROMPT_PATH                    Absolute path to the prompt markdown file.
                                       Default: src/prompts/agente_noticias_woodgrove_v1.md
  AGENT_TOOLS_BASE_URL                 Base URL of the FunctionAgentToolsCu01 Function App.
                                       If provided, registers the OpenAPI tool for the 9 RAG tools.
                                       Example: https://func-woodgrove-nwsrag-poc-dev-01-tools.azurewebsites.net
  AGENT_TOOLS_CONNECTION_ID            ARM resource ID of the Foundry→FunctionAgentToolsCu01 project connection.
                                       If provided together with AGENT_TOOLS_BASE_URL, uses project
                                       connection authentication (OpenApiProjectConnectionAuthDetails).
                                       If not provided, uses anonymous authentication (requires the
                                       Function App to have auth_level=ANONYMOUS or network-based access).

USAGE:
  python scripts/bootstrap_foundry_agent.py
  python scripts/bootstrap_foundry_agent.py --dry-run
  python scripts/bootstrap_foundry_agent.py --prompt-path /path/to/prompt.md

Official reference documentation:
- Connect Azure AI Search to Foundry agents:
  https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
- OpenAPI tools for Foundry Agent Service:
  https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/openapi
- SDK overview Foundry:
  https://learn.microsoft.com/en-us/azure/foundry/how-to/develop/sdk-overview
- Azure AI Agents client library for Python:
  https://learn.microsoft.com/en-us/python/api/overview/azure/ai-agents-readme?view=azure-python
- Prompt agent quickstart:
  https://learn.microsoft.com/en-us/azure/foundry/agents/quickstarts/prompt-agent
- Foundry Agent Service tool catalog:
  https://learn.microsoft.com/en-us/azure/foundry/agents/concepts/tool-catalog
"""
import argparse
import importlib.abc
import importlib.util
import logging
import os
import sys
from pathlib import Path
from typing import Optional


# ---------------------------------------------------------------------------
# Path setup: adds app/src to sys.path so the application modules
# can be imported without installing it.
# ---------------------------------------------------------------------------
_SCRIPT_DIR = Path(__file__).resolve().parent
_APP_SRC = _SCRIPT_DIR.parent / "src"

if str(_APP_SRC) not in sys.path:
    sys.path.insert(0, str(_APP_SRC))


# ---------------------------------------------------------------------------
# Environment loading: looks for .env in the app/src root first,
# then next to the script. Loading happens BEFORE importing settings so
# the configuration singleton picks up the correct values.
# ---------------------------------------------------------------------------
try:
    from dotenv import load_dotenv

    for _env_path in [
        _APP_SRC / ".env",
        _SCRIPT_DIR / ".env",
    ]:
        if _env_path.exists():
            load_dotenv(_env_path, override=True)
            break
except ImportError:
    pass  # python-dotenv not available; only environment variables are used


# ---------------------------------------------------------------------------
# Logging configuration
# ---------------------------------------------------------------------------
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
logger = logging.getLogger("bootstrap_foundry_agent")

logging.getLogger("azure.core.pipeline.policies.http_logging_policy").setLevel(logging.WARNING)
logging.getLogger("azure.identity").setLevel(logging.WARNING)
logging.getLogger("services.azure.key_vault_service").setLevel(logging.WARNING)


def _load_agent_tools_spec(base_url: str) -> Optional[dict]:
    """
    Loads the FunctionAgentToolsCu01 OpenAPI specification from the single source.

    Uses ``importlib.util`` to import ``openapi_schema.build_spec`` from
    ``FunctionAgentToolsCu01/src/openapi_schema.py`` without permanently adding that
    directory to ``sys.path`` or requiring the Azure Function's runtime
    dependencies (azure.functions, config, etc.).

    The module path is resolved relative to the script, assuming the
    canonical structure of the INIT monorepo:
      INIT/
        WebAppAgentChatCu01/scripts/   ← this script
        FunctionAgentToolsCu01/src/    ← openapi_schema.py

    Args:
        base_url: Base URL of the FunctionAgentToolsCu01 Function App (no trailing slash).
            Example: ``https://func-woodgrove-nwsrag-poc-dev-01-tools.azurewebsites.net``

    Returns:
        Dictionary with the full OpenAPI 3.1.0 specification, or None if the module
        cannot be loaded. In that case a WARNING is logged and the bootstrap continues
        without the OpenAPI tool.

    Documentation:
        https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/openapi
    """
    # _SCRIPT_DIR points to scripts/; go up two levels to reach INIT/
    # and then down to FunctionAgentToolsCu01/src/.
    schema_path = (
        _SCRIPT_DIR.parent.parent
        / "FunctionAgentToolsCu01"
        / "src"
        / "openapi_schema.py"
    )

    if not schema_path.exists():
        logger.warning(
            "_load_agent_tools_spec: openapi_schema.py not found at '%s'. "
            "The agent will be registered without the FunctionAgentToolsCu01 OpenAPI tool.",
            schema_path,
        )
        return None

    try:
        module_spec = importlib.util.spec_from_file_location(
            "agent_tools_openapi_schema", schema_path
        )
        if module_spec is None or module_spec.loader is None:
            logger.warning(
                "_load_agent_tools_spec: could not create ModuleSpec for '%s'.",
                schema_path,
            )
            return None

        module = importlib.util.module_from_spec(module_spec)
        assert isinstance(module_spec.loader, importlib.abc.Loader)
        module_spec.loader.exec_module(module)

        spec_dict = module.build_spec(base_url)
        logger.info(
            "_load_agent_tools_spec: OpenAPI spec loaded from '%s' "
            "(operations: %d).",
            schema_path,
            len(spec_dict.get("paths", {})),
        )
        return spec_dict

    except Exception as exc:
        logger.warning(
            "_load_agent_tools_spec: error loading openapi_schema.py: %s. "
            "The agent will be registered without the FunctionAgentToolsCu01 OpenAPI tool.",
            exc,
        )
        return None


def _load_config() -> dict:
    """
    Loads the bootstrap configuration from Key Vault with env fallback.

    Tries to connect to the Key Vault configured in KEY_VAULT_URL to
    retrieve secrets. If Key Vault is not available or a secret
    does not exist, environment variables are used as a fallback.

    Returns:
        Dict with the configuration keys required for the bootstrap.

    Raises:
        ValueError: If any required parameter is not available.
    """
    kv_client = None
    kv_url = os.environ.get("KEY_VAULT_URL")

    if kv_url:
        try:
            from services.key_vault_service import KeyVaultService

            kv_client = KeyVaultService(key_vault_url=kv_url)
            logger.info(
                "bootstrap_foundry_agent: connected to Key Vault '%s'.",
                kv_url,
            )
        except Exception as exc:
            logger.warning(
                "Could not connect to Key Vault: %s. "
                "Environment variables will be used.",
                exc,
            )

    def get(secret_name: str, env_var: str) -> Optional[str]:
        """
        Gets a value, giving the environment variable priority over Key Vault.

        Resolution order:
          1. Environment variable (env_var) — highest priority.
          2. Key Vault (secret_name) — fallback when there is no env var.
        """
        env_value = os.environ.get(env_var)
        if env_value:
            return env_value
        if kv_client:
            return kv_client.get_secret(secret_name)
        return None

    config = {
        "project_endpoint": get(
            "azure-ai-foundry-project-endpoint", "PROJECT_ENDPOINT"
        ),
        "agent_name": (
            get("app-agent-name", "AGENT_NAME")
            or os.environ.get("AGENT_NAME")
        ),
        "model_deployment": (
            get("app-agent-model-deployment", "MODEL_DEPLOYMENT_NAME")
            or os.environ.get("MODEL_DEPLOYMENT_NAME")
        ),
        "connection_id": os.environ.get("FOUNDRY_SEARCH_CONNECTION_ID"),
        "index_name": os.environ.get("AZURE_SEARCH_INDEX_NAME"),
        "prompt_path": os.environ.get("AGENT_PROMPT_PATH"),
        "reasoning_effort": os.environ.get("AGENT_REASONING_EFFORT", "high"),
        # agent_tools_base_url: base URL of the FunctionAgentToolsCu01 Function App.
        # If provided, the agent will include the 9 RAG tools as an OpenAPI tool.
        "agent_tools_base_url": os.environ.get("AGENT_TOOLS_BASE_URL"),
        # agent_tools_connection_id: ARM resource ID of the Foundry →
        # FunctionAgentToolsCu01 project connection. When provided, the OpenAPI tool uses
        # OpenApiProjectConnectionAuthDetails to inject the function key automatically.
        # Without this value, OpenApiAnonymousAuthDetails is used (requires auth_level=ANONYMOUS).
        "agent_tools_connection_id": os.environ.get("AGENT_TOOLS_CONNECTION_ID"),
    }

    required = {
        "project_endpoint": "PROJECT_ENDPOINT or secret 'azure-ai-foundry-project-endpoint'",
        "agent_name": "AGENT_NAME or secret 'app-agent-name'",
        "model_deployment": "MODEL_DEPLOYMENT_NAME or secret 'app-agent-model-deployment'",
        "connection_id": "FOUNDRY_SEARCH_CONNECTION_ID",
        "index_name": "AZURE_SEARCH_INDEX_NAME",
    }
    missing = [desc for key, desc in required.items() if not config.get(key)]
    if missing:
        raise ValueError(
            "Missing required parameters for the agent bootstrap:\n"
            + "\n".join(f"  - {m}" for m in missing)
            + "\n\nSet these variables in .env or as environment variables."
        )

    return config


def _parse_args() -> argparse.Namespace:
    """Parses the command-line arguments."""
    parser = argparse.ArgumentParser(
        description=(
            "Idempotent bootstrap of the Azure AI Foundry agent. "
            "Creates or updates the WOODGROVE news agent with the AI Search tool "
            "and optionally the 9 FunctionAgentToolsCu01 RAG tools."
        )
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        default=False,
        help="Shows what it would do without creating or updating the agent.",
    )
    parser.add_argument(
        "--prompt-path",
        default=None,
        help=(
            "Alternative path to the prompt markdown file. "
            "Default: src/prompts/agente_noticias_woodgrove_v1.md"
        ),
    )
    return parser.parse_args()


def main() -> int:
    """
    Main entry point of the agent bootstrap script.

    Returns:
        Exit code (0 = success, 1 = error).
    """
    args = _parse_args()

    logger.info("=== Azure AI Foundry agent bootstrap ===")

    try:
        config = _load_config()
    except ValueError as exc:
        logger.error("Configuration error:\n%s", exc)
        return 1

    prompt_path = args.prompt_path or config.get("prompt_path")

    agent_tools_base_url: str = config.get("agent_tools_base_url") or ""
    agent_tools_connection_id: Optional[str] = config.get("agent_tools_connection_id") or None

    logger.info("Foundry project          : %s", config["project_endpoint"])
    logger.info("Agent name               : %s", config["agent_name"])
    logger.info("Model/deployment         : %s", config["model_deployment"])
    logger.info("Connection ID (Search)   : %s", config["connection_id"])
    logger.info("Index name               : %s", config["index_name"])
    logger.info("Reasoning effort         : %s", config["reasoning_effort"])
    logger.info(
        "Agent Tools URL          : %s",
        agent_tools_base_url or "(not configured — OpenAPI tool skipped)",
    )
    logger.info(
        "Agent Tools Connection   : %s",
        agent_tools_connection_id or "(not configured — anonymous auth if the tool is used)",
    )
    logger.info("Dry run                  : %s", args.dry_run)

    try:
        from agents.prompt_loader import load_prompt

        instructions = load_prompt(
            prompt_path=prompt_path if prompt_path else None
        )
        logger.info(
            "Prompt loaded (%d characters).", len(instructions)
        )
    except (FileNotFoundError, ValueError) as exc:
        logger.error("Error loading the prompt: %s", exc)
        return 1

    # Load the FunctionAgentToolsCu01 OpenAPI spec if the URL is configured.
    # If AGENT_TOOLS_BASE_URL is not configured, openapi_spec_dict will be None
    # and the agent will be registered with the AI Search tool only.
    openapi_spec_dict: Optional[dict] = None
    if agent_tools_base_url:
        openapi_spec_dict = _load_agent_tools_spec(base_url=agent_tools_base_url)

    try:
        from agents.agent_bootstrap_service import AgentBootstrapService

        service = AgentBootstrapService(
            project_endpoint=config["project_endpoint"],
        )
    except Exception as exc:
        logger.error("Error initializing AgentBootstrapService: %s", exc)
        return 1

    # Tools registered on the agent:
    #   1. AI Search (always): vector_semantic_hybrid, top_k=35.
    #   2. FunctionAgentToolsCu01 OpenAPI (if AGENT_TOOLS_BASE_URL is configured):
    #      9 RAG tools over newsrag-index-v1 (search, count, rank, alerts, etc.)
    #      Auth: project connection if AGENT_TOOLS_CONNECTION_ID is configured,
    #            anonymous otherwise.
    bootstrap_kwargs: dict = {
        "agent_name": config["agent_name"],
        "model_deployment": config["model_deployment"],
        "instructions": instructions,
        "project_connection_id": config["connection_id"],
        "index_name": config["index_name"],
        "reasoning_effort": config["reasoning_effort"],
        "query_type": "vector_semantic_hybrid",
        "top_k": 35,
        "openapi_spec_dict": openapi_spec_dict,
        "agent_tools_connection_id": agent_tools_connection_id,
        "dry_run": args.dry_run,
    }
    result = service.bootstrap(**bootstrap_kwargs)

    if not result.success:
        logger.error(
            "Bootstrap FAILED for agent '%s': %s",
            result.agent_name,
            result.error,
        )
        return 1

    if result.created:
        logger.info(
            "Agent '%s' CREATED (id=%s).",
            result.agent_name,
            result.agent_id,
        )
    elif result.updated:
        logger.info(
            "Agent '%s' UPDATED (id=%s).",
            result.agent_name,
            result.agent_id,
        )
    else:
        logger.info(
            "Bootstrap completed without changes (dry_run) for '%s'.",
            result.agent_name,
        )

    if result.agent_id:
        print(f"AGENT_ID={result.agent_id}")
    if result.agent_version:
        print(f"AGENT_VERSION={result.agent_version}")

    logger.info("=== Agent bootstrap completed ===")
    return 0


if __name__ == "__main__":
    sys.exit(main())
