# Security & Responsible Use Policy

Maintainer: **Lucky Kuntal** (`@lucky-kuntal`)  
Repository: `https://github.com/lucky-kuntal/Unsensored-Dev`

## Supported Versions
Security patches apply to the latest `main` branch and newest release builds for:
- **Android ARM64** (`minSdk 24`, `targetSdk 36`)
- **Windows 10 / 11 x64**

## Threat Model & Local-First Design
- **Offline by Default**: LLM inference, diffusion generation, prompt enhancement, and local SQLite/Hive storage happen on-device. Network traffic occurs only when the user explicitly initiates a model download or checks releases.
- **OpenAI-Compatible Local API Server**: Bound to `127.0.0.1` (loopback) by default so external LAN devices cannot invoke inference unless the user explicitly enables LAN exposure and configures a bearer authentication token.
- **Storage & Path Hygiene**: Model download paths, file imports, API payloads, and LoRA trainer staging sanitize filenames and reject path traversal (`..`), arbitrary URL fetching without validation, or shell metacharacters in subprocess invocations.
- **Training Studio Safeguards**: Local LoRA training runs inside an isolated Python worker without shell injection, verifies SHA-256 duplicate hashes, blocks unauthorized/abusive workflows, and requires explicit user ownership attestation for imported media.

## Responsible Content Safeguards
Unsensored Dev respects local creative autonomy while refusing to facilitate severe harm:
- Hard safety boundaries against non-consensual sexual content / deepfakes, CSAM/CSAE, self-harm instruction, or cyber-exploitation remain enforced.
- Users may configure appropriate adult workflow preferences only where lawful and non-harmful, with explicit consent checks for likeness/photo transformations.

## Reporting a Vulnerability
Please **do not** disclose security vulnerabilities in public GitHub issues prior to triage.
Report vulnerabilities privately via GitHub Security Advisories on:
`https://github.com/lucky-kuntal/Unsensored-Dev/security/advisories/new`

Include:
1. Affected platform, version, and component (Flutter UI, native C++ JNI/Win32 bridge, API server, download verifier, or trainer worker).
2. Minimal reproducible steps or proof-of-concept.
3. Expected security boundary vs. observed impact.
