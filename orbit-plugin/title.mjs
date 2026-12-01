const statusPrefix = /^(?:【(待验收|已验收)】|〖(待验收|已验收)〗|\[(待验收|已验收|Pending review|Accepted)\]|(待验收|已验收|未验收|未检验)(?= ))/iu;

export const threadIDPattern = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/iu;
const clientThreadPrefix = "client-new-thread:";

export function isClientThreadID(id) {
  return typeof id === "string" && id.startsWith(clientThreadPrefix) &&
    threadIDPattern.test(id.slice(clientThreadPrefix.length));
}

export function labelFor(accepted, language) {
  if (language === "zh") return accepted ? "已验收" : "待验收";
  return accepted ? "Accepted" : "Pending review";
}

export function parseTitle(title) {
  const match = statusPrefix.exec(title);
  if (!match) return { accepted: false, original: title };
  const label = match.slice(1).find(Boolean).toLowerCase();
  return {
    accepted: label === "已验收" || label === "accepted",
    original: title.slice(match[0].length).replace(/^ /u, ""),
  };
}

export function formatTitle(title, accepted, language) {
  const { original } = parseTitle(title);
  const label = labelFor(accepted, language);
  const prefix = language === "zh" ? `【${label}】` : `[${label}]`;
  return original ? `${prefix} ${original}` : prefix;
}
