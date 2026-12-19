"""
Utility to load the WOODGROVE news agent prompt from a markdown file.

The prompt is stored in a versioned .md file in the repository, which
allows review, change history and controlled deployment without touching code.

The canonical file for the WOODGROVE news agent v1 is:
  src/prompts/agente_noticias_woodgrove_v1.md

To move to a new prompt version, update the markdown file
or pass a different path to load_prompt(); the agent is updated on the
next bootstrap deployment.

Official documentation:
- Foundry agent quickstart (prompt):
  https://learn.microsoft.com/en-us/azure/foundry/agents/quickstarts/prompt-agent
- SDK overview Foundry:
  https://learn.microsoft.com/en-us/azure/foundry/how-to/develop/sdk-overview
"""
import logging
from pathlib import Path
from typing import Optional

logger = logging.getLogger(__name__)

# Default path of the active WOODGROVE news agent prompt.
# When upgrading to a new version, change this constant or pass
# the new path as an argument to load_prompt().
_DEFAULT_PROMPT_PATH = (
    Path(__file__).resolve().parent.parent
    / "prompts"
    / "agente_noticias_woodgrove_v1.md"
)


def load_prompt(prompt_path: Optional[Path] = None) -> str:
    """
    Reads the agent prompt from a markdown file.

    If no path is passed, the default file is used:
      src/prompts/agente_noticias_woodgrove_v1.md

    The full content of the file is used as the agent's instructions.
    The instructions are the system prompt that defines the agent's behavior,
    constraints and response style.

    Args:
        prompt_path: Absolute or relative path to the .md file. If None,
            the default path of the WOODGROVE news agent v1 is used.

    Returns:
        Full content of the prompt file as a string.

    Raises:
        FileNotFoundError: If the file does not exist at the given path.
        IOError: If an error occurs while reading the file.

    Documentation:
        https://learn.microsoft.com/en-us/azure/foundry/agents/quickstarts/prompt-agent
    """
    resolved_path = Path(prompt_path) if prompt_path else _DEFAULT_PROMPT_PATH

    if not resolved_path.exists():
        raise FileNotFoundError(
            f"Prompt file not found: {resolved_path}\n"
            "Check that the path is correct and that the file exists."
        )

    content = resolved_path.read_text(encoding="utf-8")

    if not content.strip():
        raise ValueError(
            f"The prompt file is empty: {resolved_path}"
        )

    logger.info(
        "prompt_loader: prompt loaded from '%s' (%d characters).",
        resolved_path,
        len(content),
    )
    return content


def get_default_prompt_path() -> Path:
    """
    Returns the default path of the active prompt file.

    Returns:
        Path to the agente_noticias_woodgrove_v1.md file.
    """
    return _DEFAULT_PROMPT_PATH
