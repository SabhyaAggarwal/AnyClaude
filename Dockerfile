# Image used by the anyclaude installer on Windows (Docker option).
# Contains fish, jq, Claude Code and anyclaude.
FROM node:22-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends fish jq curl ca-certificates git \
    && rm -rf /var/lib/apt/lists/*

RUN npm install -g @anthropic-ai/claude-code

# CACHEBUST changes on every install, so the latest anyclaude is always downloaded.
ARG CACHEBUST=1
ARG SCRIPT_URL=https://raw.githubusercontent.com/SabhyaAggarwal/AnyClaude/main/anyclaude.fish
RUN curl -fsSL "$SCRIPT_URL" -o /usr/local/bin/anyclaude \
    && chmod +x /usr/local/bin/anyclaude

# What runs when the container starts: anyclaude first, then a shell for claude.
RUN printf '%s\n' \
    '#!/bin/sh' \
    'anyclaude' \
    'echo' \
    'echo "You are inside the anyclaude container. Run claude to start Claude Code."' \
    'echo "Your folder is at /workspace. Type exit to leave."' \
    'exec bash' \
    > /usr/local/bin/anyclaude-entry \
    && chmod +x /usr/local/bin/anyclaude-entry

ENV SHELL=/bin/bash
WORKDIR /workspace
ENTRYPOINT ["/usr/local/bin/anyclaude-entry"]
