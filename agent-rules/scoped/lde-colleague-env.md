---
paths: "packages/lde/**, local-services/lde/**, docs/lde/**"
---

# Work monorepo — LDE users and their machines

- **LDE users also work on Linux AWS dev machines that restart often.** A login or secret fix must not rely on the macOS Keychain or on the host surviving. State the OS and host lifetime in the first line, or ask once before prescribing (Greg corrected this twice, 67c38db6).
- **Load the `lde` skill before answering `lde up` troubleshooting.**
