# TerminalUI engineering principles

## Project philosophy

TerminalUI is maintained primarily to support the author's application development needs. Let those needs guide feature scope, compatibility commitments and extension points.

- Prioritise architectural coherence, correctness, predictable behaviour and ease of modification.
- Use clear abstractions and keep complexity proportional to demonstrated requirements. Avoid speculative abstractions, premature generalisation, unnecessary configuration and redundant mechanisms kept for hypothetical compatibility.
- Respect established architectural contracts. Evaluate changes by their effect on the whole system and justify added complexity by the value it delivers.
- Measure performance when it informs a design decision. Describe benchmark results in the context of the workload and conditions measured.

## Documentation principles

Documentation explains the current system. Its purpose is to reduce the effort required to understand, use and maintain TerminalUI.

### Accuracy

- Treat the implementation as the primary source of truth. Verify architectural and behavioural claims against execution paths, public interfaces and relevant tests.
- Names, comments, directory structure and existing documentation can guide investigation. Verify what the system actually does before relying on them.
- Distinguish implemented behaviour, intended contracts, current limitations and proposals. Correct inaccurate claims and keep performance statements within the scope of the evidence.
- Treat proposed README layouts and sample copy as illustrative. Before publishing capability or platform support claims, verify them against the public APIs, package configuration, and relevant tests or CI. Distinguish declared platform requirements from behaviour verified on each platform.

### Language

- Use clear, direct software engineering language and concrete explanations. Prefer established terms and introduce specialised terms only when they express a meaningful distinction.
- Explain concepts before mechanisms. Describe the purpose of a mechanism when it would otherwise be unclear.
- Keep sentences readable and preserve technical distinctions. Remove excessive qualifications and awkward compound terms.

### Scope and relevance

Give each document a clear purpose and audience.

| Document | Primary question |
| --- | --- |
| Root README | What can I do with this? |
| API guides | How do I use it? |
| Architecture | How does it work? |
| Development guide | How do I maintain it? |
| `AGENTS.md` | How should changes be approached? |

The root README explains what TerminalUI does, what developers can build with it and how to get started. Show capabilities through concise descriptions, screenshots and representative examples. Put internal implementation details in the relevant technical documentation.

Architecture documentation explains responsibilities, relationships, ownership, lifetimes, contracts, invariants and meaningful design constraints. Development documentation covers building, testing and debugging the project.

Preserve significant design rationale and non-obvious correctness requirements. Include regression scenarios only when they clarify an important contract. Omit mechanics apparent in readable code, inventories that duplicate the implementation, historical comparisons, speculative capabilities and development progress or completion summaries.

### Maintenance and review

Before making significant implementation changes, consult the relevant architecture documentation and identify the existing responsibilities, contracts and invariants affected by the change.

If the proposed implementation conflicts with the documented architecture, investigate whether the implementation, documentation or architectural design needs to change. Do not silently bypass an established contract or rewrite the documentation merely to legitimise a workaround.

After implementation, update affected documentation to describe the resulting system.

- Revise the relevant explanations in place. Remove obsolete statements and qualifications, consolidate overlap and keep terminology consistent across documents and source code.
- Use existing documents where the information fits. Use Git history for development details with no continuing documentation value.
- Review documentation as engineering work. Verify claims, examples and references. Check that each explanation belongs in the document, introduces concepts in a logical order, preserves technical distinctions and makes sense without knowledge of the development history. Remove any remaining duplication or unnecessary detail.
