// The pages Claude couldn't read in a run of Improve with AI, for its summary.
import type { AiRunView } from "./api";

type Failure = AiRunView["failed"][number];
export interface FailureGroup { message: string; pages: { id: string; number: number }[] }

/** The failed pages by what's told of them (`message`), the most common first. */
export function failureGroups(failed: Failure[], message: (e: Failure["error"]) => string): FailureGroup[] {
  const groups = new Map<string, FailureGroup>();
  for (const { page, error } of failed) {
    const text = message(error);
    const group = groups.get(text) ?? { message: text, pages: [] };
    group.pages.push({ id: page, number: error.page ?? 0 });
    groups.set(text, group);
  }
  return [...groups.values()].sort((a, b) => b.pages.length - a.pages.length);
}
