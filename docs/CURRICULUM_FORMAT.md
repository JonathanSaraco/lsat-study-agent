# Curriculum format

A curriculum is one JSON file. Two come with the app: [`Curriculum.json`](../StudyAgent/Resources/Curriculum.json) (AI Engineering) and [`LSAT.json`](../curricula/LSAT.json). To study something else, write a file in this format and choose **Settings → Import a curriculum…**. The app checks it first and tells you what's wrong if it can't be used. Switching starts a new plan and deletes the old one's history.

## Smallest useful file

```json
{
  "version": 1,
  "name": "Conversational Spanish",
  "shortName": "Spanish",
  "summary": "Enough Spanish to get by on a trip.",
  "lastReviewed": "2026-12-26",
  "goal": { "name": "your trip", "dayTitle": "Departure day" },
  "sources": [],
  "sections": [
    {
      "id": "speak", "name": "Speaking", "shortName": "Speak", "symbol": "bubble.left", "weight": 1,
      "summary": "Everyday conversation.",
      "units": [
        {
          "id": "speak-basics", "name": "Basics", "summary": "First conversations.",
          "modules": [
            {
              "id": "speak.greetings", "title": "Greetings", "summary": "Meeting people.",
              "tier": "core", "minutes": 30, "weight": 5,
              "concepts": ["Formal and informal"], "strategies": ["Say it out loud."], "traps": ["Translating word for word."],
              "drill": "Introduce yourself five ways.", "sources": [],
              "resources": [
                { "kind": "watch", "title": "Greetings for beginners", "by": "A channel you like", "url": "https://example.com/greetings", "minutes": 12 }
              ]
            }
          ]
        }
      ]
    }
  ]
}
```

## Fields worth knowing

| Field | Meaning |
|---|---|
| `goal.name` | Completes "42 days to …". |
| `goal.dates` | Optional fixed dates to pick from: `date` (yyyy-MM-dd), `label`, `note`. |
| `sections[].weight` | Share of the goal. Sections above 0 alternate in proportion to it. Use 0 for supporting material. |
| `sections[].color` | Optional hex colour, such as `"#5C59F2"`. |
| `sections[].symbol` | Any SF Symbol name. |
| `modules[].id` | Must be unique and start with the section's id and a dot. |
| `modules[].tier` | `core` is always scheduled, `extended` and `deep` as time allows. Use `activity` for things you don't rate as topics. |
| `modules[].weight` | 1 to 5. Breaks ties when picking what to review. |
| `modules[].role` | How the planner uses it. See below. |
| `modules[].resources` | What to learn the topic from, best starting point first. `kind` is `watch`, `read`, `book` or `practice`. `title` is required. `by`, `url`, `minutes` and `note` are optional. Links must be http or https. |
| `infoPages` | Optional background pages for the study guide: `title`, `subtitle`, `symbol`, `items`. |

## Roles

| Role | What the planner does |
|---|---|
| *(left out)* or `learn` | A topic. Studied once, and brought back if you rate it Lost or Shaky. |
| `practice` | A repeatable drill, one per section. Fills spare sessions, shared out by section weight. |
| `project` | Something you make. Each gets a session in the second half of the plan. |
| `checkpoint` | A full test of yourself, such as a practice exam. The first one is used as the baseline. |
| `checkpointReview` | Scheduled after every checkpoint. |
| `wrapUp` | The light session at the end. |

Only `learn` modules are required. If a role is missing, the plan leaves that phase out.
