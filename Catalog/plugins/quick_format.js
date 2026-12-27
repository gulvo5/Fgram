// Fgram JS Plugin: Quick Format
// Runs inside JavaScriptCore sandbox (FgramPluginEngine)

function onLoad() {
  fgram.log("Quick Format plugin loaded");
}

function onOutgoingMessage(ctx) {
  if (!ctx || typeof ctx.text !== "string") return ctx;
  const formatted = ctx.text
    .replace(/ -- /g, " — ")
    .replace(/[ \t]+\n/g, "\n")
    .trim();
  return { text: formatted, cancelled: false };
}

function onUnload() {
  fgram.log("Quick Format plugin unloaded");
}
