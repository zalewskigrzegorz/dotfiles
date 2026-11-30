---
name: work-board-priority
description: Set priority on issues of the work team board and order the cards in a column. Priority is the org-level issue field Priority (Urgent/High/Medium/Low), not a project field and never a p1-style label. Use on "priorytet na tasku", "ustaw priorytety na boardzie", "posortuj This Week", "set priority on the board", "reorder the board".
---

# Work board: priority and card order

Org from `$WORK_GITHUB_ORG`; the board is the team project from work-context.
`gh project field-list` shows no Priority: it is an **org issue field**, not a project field (one session lost a dozen GraphQL introspection calls on this).

## 1. Field and option ids (one query)

```bash
gh api graphql -f query='query($o:String!){organization(login:$o){issueFields(first:20){nodes{__typename ... on IssueFieldSingleSelect{id name options{id name}}}}}}' -f o="$WORK_GITHUB_ORG"
```

## 2. Set it on one issue, verify, then loop

```bash
gh api graphql -f query='mutation($i:ID!,$f:ID!,$v:ID!){setIssueFieldValue(input:{issueId:$i,issueFields:[{fieldId:$f,singleSelectOptionId:$v}]}){clientMutationId}}' -f i=<issue node id> -f f=<field id> -f v=<option id>
gh api graphql -f query='query($i:ID!){node(id:$i){... on Issue{issueFieldValues(first:10){nodes{... on IssueFieldSingleSelectValue{name field{... on IssueFieldSingleSelect{name}}}}}}}}' -f i=<issue node id>
```

`issueId` is the issue's node id (`gh issue view <n> --json id`), not the project item id. A mutation can exit 0 with `errors` in the body: check it.

## 3. Card order in a column

`updateProjectV2ItemPosition(input:{projectId, itemId, afterId})`, chained: each card after the previous one. Without `afterId` the card goes to the top. Cards in This Week stand by priority (Greg's rule).
