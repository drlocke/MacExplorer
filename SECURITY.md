# Security Policy

## Supported versions

Security fixes are made for the **latest release** of MacExplorer only. Please make sure you can
reproduce an issue with the [latest release](https://github.com/drlocke/MacExplorer/releases/latest)
or with the current `main` branch before reporting it.

| Version | Supported |
|---|---|
| Latest release | Yes |
| Older releases | No |
| `main` branch | Yes (fixes land here first) |

## Reporting a vulnerability

**Please do not report security vulnerabilities in public issues, discussions or pull requests.**

Report them privately through GitHub's private vulnerability reporting:

**[Report a vulnerability](https://github.com/drlocke/MacExplorer/security/advisories/new)**

(or open the repository's **Security** tab and choose **Report a vulnerability**).

Please include:

- the MacExplorer version (MacExplorer ▸ About MacExplorer) and your macOS version,
- a description of the issue and its impact,
- steps to reproduce, or a proof of concept,
- any ideas you have for a fix.

## What to expect

- We aim to acknowledge your report within a few days.
- We will keep you informed while we investigate and fix the issue, and agree with you on the timing of
  the disclosure.
- Once a fix is released, we publish a GitHub security advisory. We are happy to credit you there
  unless you prefer to stay anonymous.

MacExplorer is maintained by volunteers, so response times can vary. Thank you for helping keep
MacExplorer and its users safe.

## Scope

In scope: the MacExplorer app, its command-line tool `mxopen`, the build and install scripts in this
repository, and the project website in `site/`.

Out of scope: vulnerabilities in macOS itself or in other apps (please report those to their vendors),
and issues that require an already compromised Mac or administrator access that the user granted on
purpose.
