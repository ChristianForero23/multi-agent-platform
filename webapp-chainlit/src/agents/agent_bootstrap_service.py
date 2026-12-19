"""
Idempotent bootstrap service for the Azure AI Foundry agent.

Creates or updates the WOODGROVE news agent using:
  - The markdown prompt from src/prompts/agente_noticias_woodgrove_v1.md
  - The Azure AI Search tool configured with project_connection_id and index_name
  - The FunctionAgentToolsCu01 OpenAPI tool (9 RAG tools over newsrag-index-v1)
  - The model deployment given by the MODEL_DEPLOYMENT_NAME variable

Upsert policy (idempotent):
  - If the agent exists by name     → updates instructions, model and tools.
  - If the agent does NOT exist     → creates it with the given name.

The Foundry project → AI Search connection was created beforehand by IaC (Bicep).
This script does NOT create the connection; it only references it to configure the tool.
The project_connection_id is the ARM resource ID of the IaC connection.

The FunctionAgentToolsCu01 OpenAPI tool is registered with:
  - OpenApiProjectConnectionAuthDetails if agent_tools_connection_id is provided.
  - OpenApiAnonymousAuthDetails as a fallback (requires auth_level=ANONYMOUS on the Function).

PREREQUISITES to run this script:
  1. The IaC infrastructure has been deployed (including the Search project connection).
  2. The Azure AI Search index already exists.
  3. The model deployment exists in the Foundry Hub.
  4. If the OpenAPI tool is used: FunctionAgentToolsCu01 is deployed and AGENT_TOOLS_BASE_URL is configured.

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
import logging
from dataclasses import dataclass
from typing import Optional

from azure.ai.projects import AIProjectClient

# azure-ai-projects v2.0.1 API models used to configure the agent,
# the Azure AI Search tool and the Parent Retriever OpenAPI tool.
# - AzureAISearchTool: defines the tool type (discriminator="azure_ai_search").
# - AzureAISearchToolResource: holds the list of indexes.
# - AISearchIndexResource: links project_connection_id + index_name.
# - OpenApiTool: defines the tool type (discriminator="openapi").
# - OpenApiFunctionDefinition: holds the JSON spec, name, description and auth.
# - OpenApiAnonymousAuthDetails: anonymous auth, no additional credentials.
# - PromptAgentDefinition: defines a "prompt" agent with model, instructions and tools.
# Doc AI Search: https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
# Doc OpenAPI:   https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/openapi
from azure.ai.projects.models import (
    AISearchIndexResource,
    AzureAISearchQueryType,
    AzureAISearchTool,
    AzureAISearchToolResource,
    OpenApiAnonymousAuthDetails,
    OpenApiFunctionDefinition,
    OpenApiProjectConnectionAuthDetails,
    OpenApiProjectConnectionSecurityScheme,
    OpenApiTool,
    PromptAgentDefinition,
)
from azure.core.exceptions import ResourceNotFoundError
from azure.identity import DefaultAzureCredential

# Default values for the AI Search tool.
# vector_semantic_hybrid: BM25 keyword + ANN vector + semantic reranking.
# Semantic reranking reorders results using natural language understanding,
# maximizing precision for water and sanitation news.
# Doc: https://learn.microsoft.com/en-us/azure/search/semantic-search-overview
DEFAULT_SEARCH_QUERY_TYPE = AzureAISearchQueryType.VECTOR_SEMANTIC_HYBRID
DEFAULT_SEARCH_TOP_K = 35

logger = logging.getLogger(__name__)


@dataclass
class AgentBootstrapResult:
    """
    Result of the Foundry agent bootstrap operation.

    Attributes:
        agent_id: ID of the created or updated agent.
        agent_name: Agent name.
        created: True if the agent was created in this run.
        updated: True if the agent already existed and was updated.
        skipped: True if dry_run=True and no changes were made.
        error: Error message if the operation failed, None if it succeeded.
    """

    agent_id: Optional[str] = None
    agent_name: Optional[str] = None
    agent_version: Optional[str] = None
    created: bool = False
    updated: bool = False
    skipped: bool = False
    error: Optional[str] = None

    @property
    def success(self) -> bool:
        """Indicates whether the operation finished without errors."""
        return self.error is None


class AgentBootstrapService:
    """
    Idempotent service for creating and updating Foundry agents.

    Manages the agent lifecycle using the azure.ai.projects API:
      - Looks up the agent by name in the Foundry project.
      - If it exists, updates its instructions, model and tools.
      - If it does not exist, creates it with the given parameters.

    The Azure AI Search tool is configured using the project_connection_id
    of the project connection created by IaC (Bicep), NOT by injecting
    the endpoint or API key directly into the agent.

    Documented constraints:
      - The AI Search tool points to ONE SINGLE index per configuration.
      - AI Search and the Foundry Project must be in the same tenant.
      - If AI Search uses private networking, the project connection must
        use managed identity; this service does not change the connection auth.
    Doc: https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search

    SDK documentation:
      https://learn.microsoft.com/en-us/python/api/overview/azure/ai-agents-readme?view=azure-python
    """

    def __init__(
        self,
        project_endpoint: str,
        credential=None,
    ) -> None:
        """
        Initializes the AIProjectClient used to manage agents.

        Args:
            project_endpoint: AI Foundry project endpoint.
                Format: https://<hub>.cognitiveservices.azure.com/api/projects/<project>
            credential: Azure credential. If None, DefaultAzureCredential is used.
                In CI/CD without an assigned identity, pass an explicit credential.

        Client documentation:
            https://learn.microsoft.com/en-us/azure/foundry/how-to/develop/sdk-overview
        """
        resolved_credential = credential or DefaultAzureCredential()

        # AIProjectClient: main Azure AI Foundry client.
        # Provides access to agents, connections, deployments and more.
        # Doc: https://learn.microsoft.com/en-us/azure/foundry/how-to/develop/sdk-overview
        self._client = AIProjectClient(
            endpoint=project_endpoint,
            credential=resolved_credential,
        )

    def _find_agent_by_name(self, agent_name: str):
        """
        Looks up an existing agent by name using agents.get().

        In the azure-ai-projects v2.0.1 API, agents are identified by
        name (not by ID). agents.get(agent_name) returns the agent if it exists
        or raises ResourceNotFoundError if it does not.

        Args:
            agent_name: Name of the agent to look up.

        Returns:
            AgentDetails object if it exists, None if it was not found.
        """
        try:
            agent = self._client.agents.get(agent_name)
            logger.info(
                "AgentBootstrapService: found existing agent '%s'.",
                agent_name,
            )
            return agent
        except ResourceNotFoundError:
            return None
        except Exception as exc:
            logger.warning(
                "AgentBootstrapService: error looking up agent '%s': %s. "
                "Assuming it does not exist.",
                agent_name,
                exc,
            )
            return None

    def _build_openapi_tool(
        self,
        spec_dict: dict,
        connection_id: Optional[str] = None,
    ) -> OpenApiTool:
        """
        Builds the FunctionAgentToolsCu01 OpenAPI tool for the agent.

        Registers the 9 FunctionAgentToolsCu01 RAG tools as an OpenApiTool.
        The spec is received as a dictionary already built from the single source
        ``openapi_schema.build_spec()``, ensuring consistency between the
        Function's HTTP contract and the tool definition in Foundry.

        Authentication:
          - If ``connection_id`` is provided: OpenApiProjectConnectionAuthDetails.
            The project connection stores the function key and Foundry injects it
            automatically on every call (``x-functions-key`` header).
            Requires a Custom/ApiKey project connection to exist in Foundry.
          - Without ``connection_id``: OpenApiAnonymousAuthDetails.
            Works if the Function App has ``auth_level=ANONYMOUS`` or if
            security is handled at the network level (VNET, IP restrictions).

        Args:
            spec_dict: OpenAPI 3.1.0 specification dictionary.
                Generated by ``FunctionAgentToolsCu01/src/openapi_schema.build_spec(base_url)``.
            connection_id: ARM resource ID of the Foundry → FunctionAgentToolsCu01 project connection.
                When provided, enables automatic function-key authentication.

        Returns:
            OpenApiTool configured with the FunctionAgentToolsCu01 spec.

        Documentation:
            https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/openapi
        """
        if connection_id:
            # OpenApiProjectConnectionAuthDetails: Foundry automatically injects
            # the credential stored in the project connection (function key).
            # Doc: https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/openapi
            auth: OpenApiAnonymousAuthDetails | OpenApiProjectConnectionAuthDetails = (
                OpenApiProjectConnectionAuthDetails(
                    security_scheme=OpenApiProjectConnectionSecurityScheme(
                        project_connection_id=connection_id,
                    )
                )
            )
            logger.info(
                "_build_openapi_tool: using project connection authentication '%s'.",
                connection_id,
            )
        else:
            # Anonymous fallback: valid when auth_level=ANONYMOUS or network-based access.
            auth = OpenApiAnonymousAuthDetails()
            logger.info(
                "_build_openapi_tool: using anonymous authentication "
                "(requires auth_level=ANONYMOUS on the Function App)."
            )

        function_definition = OpenApiFunctionDefinition(
            name="woodgrove_agent_tools",
            description=(
                "9 RAG tools over the newsrag-index-v1 Azure AI Search index. "
                "They cover semantic search, counts per period, region ranking, "
                "source retrieval, report metrics, negative alerts, "
                "distribution by category, related-event search and "
                "quality-flag detection in news about the national sanitation sector."
            ),
            spec=spec_dict,
            auth=auth,
        )

        return OpenApiTool(openapi=function_definition)

    def _build_search_tool(
        self,
        project_connection_id: str,
        index_name: str,
        query_type: str = DEFAULT_SEARCH_QUERY_TYPE,
        top_k: int = DEFAULT_SEARCH_TOP_K,
    ) -> AzureAISearchTool:
        """
        Builds the Azure AI Search tool for the agent.

        Uses the project connection created by IaC (Bicep) and the name of the
        existing index. The tool lets the agent query the index
        to ground answers in sanitation-sector news (grounding).

        Available search types (AzureAISearchQueryType):
          - simple               : BM25 keyword (exact text).
          - semantic             : semantic reranking over keyword results.
          - vector               : ANN vector search only.
          - vector_simple_hybrid : BM25 keyword + ANN vector (recommended).
          - vector_semantic_hybrid: keyword + vector + semantic reranking (highest quality).
        Doc: https://learn.microsoft.com/en-us/azure/search/hybrid-search-overview

        Constraint: the tool points to ONE SINGLE index. If multiple
        indexes are required, create multiple tools or a unified index.

        Args:
            project_connection_id: ARM resource ID of the Foundry → AI Search
                project connection. Taken from the IaC output foundrySearchConnectionId.
            index_name: Name of the Azure AI Search index to query.
            query_type: Search type. Default: vector_simple_hybrid.
            top_k: Number of documents (chunks) to retrieve and present to the model.
                Default: 35. Valid range: 1–50.

        Returns:
            AzureAISearchTool configured with the connection and index.

        Documentation:
            https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
        """
        # AzureAISearchTool links the agent to the index through the
        # Foundry project connection. It does not expose the endpoint or API key
        # directly: it uses the project connection's authentication.
        #
        # API v2.0.1: the hierarchy is:
        #   AzureAISearchTool
        #     └── azure_ai_search: AzureAISearchToolResource
        #           └── indexes: [AISearchIndexResource(...)]
        #
        # Doc: https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
        return AzureAISearchTool(
            azure_ai_search=AzureAISearchToolResource(
                indexes=[
                    AISearchIndexResource(
                        project_connection_id=project_connection_id,
                        index_name=index_name,
                        query_type=query_type,
                        top_k=top_k,
                    )
                ]
            )
        )

    @staticmethod
    def _extract_agent_version(agent_obj) -> Optional[str]:
        """Extracts the agent version from versions.latest.version (SDK v2.0.1+)."""
        try:
            d = agent_obj.as_dict() if hasattr(agent_obj, "as_dict") else {}
            version = d.get("versions", {}).get("latest", {}).get("version")
            return str(version) if version else None
        except Exception:
            return str(getattr(agent_obj, "version", "")) or None

    def bootstrap(
        self,
        agent_name: str,
        model_deployment: str,
        instructions: str,
        project_connection_id: str,
        index_name: str,
        reasoning_effort: str = "high",
        query_type: str = DEFAULT_SEARCH_QUERY_TYPE,
        top_k: int = DEFAULT_SEARCH_TOP_K,
        openapi_spec_dict: Optional[dict] = None,
        agent_tools_connection_id: Optional[str] = None,
        dry_run: bool = False,
    ) -> AgentBootstrapResult:
        """
        Creates or updates the Foundry agent (upsert-by-name policy).

        Flow:
          1. Builds the Azure AI Search tool with the project connection.
          2. If ``openapi_spec_dict`` is provided, builds the Parent Retriever
             OpenAPI tool with anonymous authentication.
          3. Looks up the agent by name in the project.
          4. If it does NOT exist → creates the agent.
          5. If it exists         → updates instructions, model and tools.
          6. If dry_run           → reports but makes no changes.

        PREREQUISITES:
          - The Foundry→Search project connection must exist (created by IaC).
          - The AI Search index must exist (created by bootstrap_search_index.py).
          - The model deployment must exist in the Foundry Hub.
          - If openapi_spec_dict is provided: the parent_retriever Function App must
            be deployed with auth_level=ANONYMOUS.

        Args:
            agent_name: Name of the agent in the Foundry project.
            model_deployment: Model deployment name (IaC output: llmAgentDeploymentName).
            instructions: Full system prompt loaded from the markdown file.
            project_connection_id: ARM resource ID of the Foundry → AI Search
                project connection. IaC output: foundrySearchConnectionId.
            index_name: AI Search index name.
            reasoning_effort: Reasoning level for the prompt agent.
                Expected values: "low", "medium", "high".
                If the SDK version does not support this field, it is skipped
                automatically without breaking the deployment.
            query_type: Search type for the AI Search tool.
                Values: "simple", "semantic", "vector",
                         "vector_simple_hybrid" (default), "vector_semantic_hybrid".
                Doc: https://learn.microsoft.com/en-us/azure/search/hybrid-search-overview
            top_k: Chunks to retrieve from AI Search (1–50). Default: 35.
            openapi_spec_dict: FunctionAgentToolsCu01 OpenAPI 3.1.0 specification
                as a dictionary. Generated by ``openapi_schema.build_spec(base_url)``.
                If None, the agent will only have the AI Search tool.
                Doc: https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/openapi
            agent_tools_connection_id: ARM resource ID of the Foundry →
                FunctionAgentToolsCu01 project connection. If provided, enables automatic
                function-key auth via OpenApiProjectConnectionAuthDetails.
                If None and openapi_spec_dict is provided, anonymous authentication is used.
            dry_run: If True, makes no changes; only reports what it would do.

        Returns:
            AgentBootstrapResult with the result of the operation.

        Documentation:
            https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
            https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/openapi
            https://learn.microsoft.com/en-us/azure/search/hybrid-search-overview
        """
        logger.info(
            "AgentBootstrapService: starting bootstrap of agent '%s' "
            "(model=%s, reasoning_effort=%s, index=%s, query_type=%s, top_k=%d, "
            "openapi_tool=%s, dry_run=%s).",
            agent_name,
            model_deployment,
            reasoning_effort,
            index_name,
            query_type,
            top_k,
            "yes" if openapi_spec_dict else "no",
            dry_run,
        )

        try:
            # Build the AI Search tool using the IaC project connection.
            # Doc: https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/ai-search
            search_tool = self._build_search_tool(
                project_connection_id=project_connection_id,
                index_name=index_name,
                query_type=query_type,
                top_k=top_k,
            )

            # Build the tool list: Search is always present;
            # the Parent Retriever OpenAPI tool if the spec is provided.
            tools = [search_tool]
            if openapi_spec_dict:
                # Doc: https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/tools/openapi
                openapi_tool = self._build_openapi_tool(
                    spec_dict=openapi_spec_dict,
                    connection_id=agent_tools_connection_id,
                )
                tools.append(openapi_tool)
                logger.info(
                    "AgentBootstrapService: FunctionAgentToolsCu01 OpenAPI tool "
                    "included in the agent definition (openapi_tool=yes)."
                )

            existing_agent = self._find_agent_by_name(agent_name)

            # PromptAgentDefinition: defines a "prompt" agent with model,
            # instructions and tools. It is the definition accepted by _create_agent
            # and _update_agent in the azure-ai-projects v2.0.1 API.
            # Doc: https://learn.microsoft.com/en-us/azure/foundry/agents/quickstarts/prompt-agent
            agent_definition_kwargs = {
                "model": model_deployment,
                "instructions": instructions,
                "tools": tools,
                "reasoning_effort": reasoning_effort,
            }
            try:
                agent_definition = PromptAgentDefinition(**agent_definition_kwargs)
            except TypeError:
                # Compatibility with SDK versions that do not yet expose
                # reasoning_effort in PromptAgentDefinition.
                logger.warning(
                    "AgentBootstrapService: the current SDK does not support "
                    "'reasoning_effort' in PromptAgentDefinition. "
                    "Continuing without that field."
                )
                agent_definition = PromptAgentDefinition(
                    model=model_deployment,
                    instructions=instructions,
                    tools=tools,
                )

            if dry_run:
                action = "update" if existing_agent else "create"
                logger.info(
                    "[DRY RUN] Would %s agent '%s' with model='%s', "
                    "index='%s', query_type='%s', top_k=%d, connection='%s', "
                    "tools=%d.",
                    action,
                    agent_name,
                    model_deployment,
                    index_name,
                    query_type,
                    top_k,
                    project_connection_id,
                    len(tools),
                )
                return AgentBootstrapResult(
                    agent_name=agent_name,
                    agent_version=str(getattr(existing_agent, "version", "")) or None,
                    skipped=True,
                )

            if existing_agent:
                # Update the existing agent by name.
                # In the v2.0.1 API agents are identified by name,
                # not by ID. _update_agent applies the new definition and
                # only creates a new version if there were changes.
                # Doc: https://learn.microsoft.com/en-us/azure/foundry/agents/quickstarts/prompt-agent
                updated = self._client.agents._update_agent(
                    agent_name=agent_name,
                    definition=agent_definition,
                )
                logger.info(
                    "AgentBootstrapService: agent '%s' updated.",
                    agent_name,
                )
                return AgentBootstrapResult(
                    agent_id=getattr(updated, "name", agent_name),
                    agent_name=agent_name,
                    agent_version=self._extract_agent_version(updated),
                    updated=True,
                )

            # Create the agent if it does not exist.
            # The agent becomes visible in the Azure AI Foundry portal
            # under the project given in project_endpoint.
            # _create_agent is the public method in the v2.0.1 API.
            # Doc: https://learn.microsoft.com/en-us/azure/foundry/agents/quickstarts/prompt-agent
            created = self._client.agents._create_agent(
                name=agent_name,
                definition=agent_definition,
            )
            logger.info(
                "AgentBootstrapService: agent '%s' created successfully.",
                agent_name,
            )
            return AgentBootstrapResult(
                agent_id=getattr(created, "name", agent_name),
                agent_name=agent_name,
                agent_version=self._extract_agent_version(created),
                created=True,
            )

        except Exception as exc:
            error_msg = str(exc)
            logger.error(
                "AgentBootstrapService: error during bootstrap of agent "
                "'%s': %s",
                agent_name,
                error_msg,
            )
            return AgentBootstrapResult(
                agent_name=agent_name,
                error=error_msg,
            )
