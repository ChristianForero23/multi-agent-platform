// chainlit.config.js — note: in Chainlit 2.9.x the UI and `confirm_new_chat`
// are configured in .chainlit/config.toml (see docs/chainlit-ui-config.md).
module.exports = {
  project: {
    id: "asistente-sbs"
  },
  ui: {
    name: "SBS Assistant",
    logo: "/public/SBS_logotipo.svg.png",
    showInput: true,
    showHeader: true,
    showSidebar: true,
    theme: {
      default: "dark",
      dark: {
        primary: "#082566",
        background: "#121212",
        text: "#ffffff"
      },
      light: {
        primary: "#082566",
        background: "#ffffff",
        text: "#000000"
      }
    }
  },
  features: {
    chatHistory: true
  }
};
