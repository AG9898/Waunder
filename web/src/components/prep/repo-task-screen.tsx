/**
 * A repository-task attempt in whichever state it is in: the IDE while in progress, the
 * in-browser grader once submitted, and the review once graded. Loaded lazily from the attempt
 * screen, so CodeMirror and the runner stay out of the main bundle.
 */
import type { PrepAttempt } from "../../api/schemas";
import { RepoTaskGrader } from "./repo-task-grader";
import { RepoTaskIde } from "./repo-task-ide";
import { RepoTaskReview } from "./repo-task-review";

export default function RepoTaskScreen({ attempt }: { attempt: PrepAttempt }) {
  if (attempt.repo_result !== null)
    return <RepoTaskReview attempt={attempt} result={attempt.repo_result} />;
  if (attempt.status === "grading") return <RepoTaskGrader attempt={attempt} />;
  return <RepoTaskIde attempt={attempt} />;
}
