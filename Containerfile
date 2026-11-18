FROM docker.io/library/debian:trixie-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates curl git gzip passwd procps tar tmux \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --create-home --user-group --shell /bin/bash agent \
    && install -d -o agent -g agent /workspace

USER agent
ENV HOME=/home/agent
ENV PATH=/home/agent/.local/bin:$PATH
WORKDIR /workspace

RUN /bin/bash -o pipefail -c '\
    curl -fsSL https://chatgpt.com/codex/install.sh | sh \
    && curl -fsSL https://gh.io/copilot-install | bash \
    && codex --version \
    && copilot --version'

RUN codex mcp add github \
    --url https://api.githubcopilot.com/mcp/readonly \
    --bearer-token-env-var CODEX_GITHUB_PAT

CMD ["/bin/bash"]

