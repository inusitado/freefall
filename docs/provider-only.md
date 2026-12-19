# Protected macOS app

This fork changes the macOS GUI. Run `make app-adhoc` on Apple silicon to build it with the hash-locked Python runtime. Open `app/build/Freefall.app`. The standalone Python CLI, other OS clients and the original project's downloadable releases have separate policies.

## Starting a session

The app asks for authorization on every launch. It ignores automatic model selection and legacy consent. Demo uses blank frames, no key and no external API. For a real session, select an API, model and window scope. The API key is saved to the login Keychain without a remote validation call. The request may contain prompts and images, including any text visible in them. The GUI does not send accessibility trees, focused-field values or active-window names. It can share multiple windows that belong to the selected process. Choose one application to limit capture and enable targeted input. Full-screen sharing exposes the entire display and does not enable untargeted typing or clicking.

| Choice | Only allowed application API |
| --- | --- |
| Demo | None |
| OpenAI | `https://api.openai.com/v1/responses` |
| Anthropic | `https://api.anthropic.com/v1/messages` |
| Gemini | `https://generativelanguage.googleapis.com/v1beta/models/<model>:streamGenerateContent?alt=sse` |
| DeepSeek | `https://api.deepseek.com/chat/completions` |

Disconnect before switching. The app starts an isolated bundled Python with one key and an authenticated loopback session. The service ignores user config files, custom endpoints, environment proxies and other provider keys. HTTP requests must match the selected POST route. Redirects, child processes from the brain, external control sockets, Live, speech, downloads, updater, app notes and task memory are disabled. This excludes routers, Codex plan access and unverified local forwarding servers. The safety checker is local.

The GUI prompts for each external action, including opening a link, typing, clicks and copying a region. Check the exact destination and contents. Decline unexpected requests. Background input requires the original process and an identifiable control in its focused window. The same Accessibility object is rechecked after approval. A restart requires selecting the application again. Only single left clicks, direct text insertion and the Accessibility actions for Return and Escape are eligible. Drive, synthetic key and mouse events, numbered elements, held keys, scrolling, dragging and modifier shortcuts are unavailable. Some operations also trigger the original risk confirmation. An app you authorize can communicate independently, including as soon as it opens a link.

## Assurance boundary

These checks apply to this build's application code. They are not a machine-wide firewall. They assume an intact executable and runtime, a trusted OS, working TLS and an uncompromised user account. Normal infrastructure such as DNS still handles connection metadata. Provider-side handling, other applications and manual copy or sharing are outside this boundary. Re-audit before updating.

Run `pytest tests/test_provider_only.py tests/test_provider_transport.py` and `app/scripts/test.sh --filter ProviderOnly` for policy tests. The signed bundle supports `Freefall --self-test DIR` with simulated input and no real credentials. Verify the flags `provider_only`, `brain_bundled`, `unapproved_open_blocked`, `disclosure_gate_held` and `ok` in the result.
