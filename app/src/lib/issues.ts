import type { IssueView, PageStatus } from "./api";
import { languageName, t } from "./i18n";

export function issueMessage(issue: IssueView): string {
  switch (issue.kind) {
    case "textAtEdge": return t("issue-text-at-edge", { edge: issue.edge ?? "top" });
    case "inkAtEdge": return t("issue-ink-at-edge", { edge: issue.edge ?? "top" });
    case "tilted": return t("issue-tilted", { degrees: Math.abs(issue.degrees ?? 0) });
    case "blank": return t("issue-blank");
    case "noText": return t("issue-no-text");
    case "hardToRead": return t("issue-hard-to-read");
  }
}

/** Tesseract model name → BCP 47, for the few names the UI shows. */
const modelTags: Record<string, string> = {
  eng: "en", fin: "fi", swe: "sv", deu: "de", fra: "fr", spa: "es", ita: "it", nld: "nl", dan: "da", nor: "no", est: "et", por: "pt", pol: "pl",
};

export function modelName(model: string): string {
  return model.split("+").map((m) => languageName(modelTags[m] ?? m)).join(" + ");
}

export function statusText(status: PageStatus): string {
  switch (status.kind) {
    case "notRead": return t("status-not-read");
    case "reading": return t("status-reading");
    case "waiting": return t("status-waiting", { language: modelName(status.model) });
    case "ok": return t("status-ok");
    case "warning": return t("status-warning");
    case "error": return t("status-error");
    case "imageMissing": return t("status-image-missing");
  }
}
