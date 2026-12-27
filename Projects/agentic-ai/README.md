# Agentic AI Project

**Course project · December 2026** · Seneca Polytechnic

This course was about directing, constraining and evaluating AI coding agents, not about writing the code by hand. Claude Code wrote the code, as the course required. My job was to specify each control, run it, test it against the course checkers and my own edge cases, and report what happened. My reports document that.

I am publishing results and lessons here. The code includes the professor's materials, so I am not publishing it.

## What I directed and tested
A Python **ReAct agent harness** with:
- a human-approval gate on shell commands,
- output clipping, context windowing and compaction,
- persistent memory (remember and forget) and BM25 note search,
- Playwright browser tools restricted to one allowed origin.

## Measured results
| Change | Effect | Trade-off I saw |
|---|---|---|
| Clipping and windowing | Input tokens down 62% (30.8K to 11.8K) | The model lost information it needed |
| Compaction | Tokens down 47% (47.4K to 25.2K) | One invented answer |
| Note search | A session's tokens down 54% (12.7K to 5.8K) | It removed all 6 approval prompts |
| Memory on | 4.4K tokens, from 5.8K | |

## Browser agents
I directed Claude Code to build two Playwright agents for a web SOC console: one that works from page structure (named elements) and one that works from screenshots with numbered marks. Both were restricted to a single origin. I tested them on my own pages and inputs and compared token cost, dialog handling and target selection.

## Multi-agent workflow
A Planner, Analyst, Checker and Reporter analysed a 655,147-line SSH log and produced a 445-address block rule that blocked no real users. I wrote the request and inputs and checked the results with independent `grep`, `sort` and `uniq` recounts. I reran it on a second, local model (qwen3:8b on CPU), which did not finish.

## Two-agent workflow
Two Claude Code agents with a file-based mailbox hand-off and a five-minute fallback analysed authentication logs and port scans. All checks passed (the fallback never triggered).

## Honest limits
I understand what each control does and where it sits in the loop, but I cannot walk through every line of the generated code.

---

<sub>Educational work. AI coding agents wrote the code, as the course required.</sub>
