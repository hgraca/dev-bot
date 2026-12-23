---
layout: home
title: DevBot
---

<section class="hero">
  <div class="container">
    <div class="hero-badge">Open Source &middot; Pair Programming Agent &middot; Remembers your project &middot; Bring your own modules</div>
    <h1>Your coding agent, supercharged</h1>
    <p class="hero-subtitle">
      DevBot is a meta-harness that provides a <strong>pair programming partner</strong> that never forgets — persistent memory shared across colleagues and codebases,
      deep codebase understanding, and instant context across sessions.<br>
      Install once, use in every project.<br>
      Use with OpenCode or ClaudeCode.<br>
    </p>
    <div class="hero-why">
      <h2>Why DevBot?</h2>
      <p class="hero-why-lead">If any of these resonate with you, DevBot was built for it.</p>
      <ul class="highlight-list highlight-list-scenarios">
        <li>
          <span class="check" aria-hidden="true">&#x2192;</span>
          <span>You work in several projects, each should have their own memory and also a shared global memory</span>
        </li>
        <li>
          <span class="check" aria-hidden="true">&#x2192;</span>
          <span>You work in a team and you want to share and build your projects knowledge bases (memories) together</span>
        </li>
        <li>
          <span class="check" aria-hidden="true">&#x2192;</span>
          <span>You work in a team where members are using different harnesses but you want everyone's agents working in the same way, with similar outputs and outcomes</span>
        </li>
        <li>
          <span class="check" aria-hidden="true">&#x2192;</span>
          <span>You want your agents to have all skills they need to develop projects following industry best practices</span>
        </li>
        <li>
          <span class="check" aria-hidden="true">&#x2192;</span>
          <span>You want a set of curated, cheap, performant set of tools for your agents to use</span>
        </li>
        <li>
          <span class="check" aria-hidden="true">&#x2192;</span>
          <span>You work with several harness instances open but don't want to duplicate MCP servers with each instance</span>
        </li>
      </ul>
    </div>
  </div>
</section>

<section class="section section-alt showcase">
  <div class="container">
    <div class="showcase-row">
      <button type="button" class="showcase-zoom"
              data-lightbox="{{ '/imgs/DevBot%20structure.png' | relative_url }}"
              aria-label="Enlarge the DevBot structure diagram">
        <img src="{{ '/imgs/DevBot%20structure.png' | relative_url }}"
             width="4416" height="4352"
             alt="DevBot architecture: one install at ~/.local/share/dev-bot/ acting as the single source of truth, linked from each project's agents directory and adapted to OpenCode and ClaudeCode"
             loading="lazy" decoding="async">
      </button>
      <div class="showcase-copy">
        <h2>One install, many projects</h2>
        <p>DevBot installs once at <code>~/.local/share/dev-bot/</code> and is the single source of truth for agentic tooling. <code>devbot init</code> writes a small per-project footprint &mdash; config, checksum, <code>agents/</code> &mdash; and links the rest back to the install; a config-hash mismatch re-inits every project automatically.</p>
      </div>
    </div>

    <div class="showcase-row">
      <div class="showcase-copy">
        <h2>The assignment lifecycle</h2>
        <p>Every assignment runs the same eight stages &mdash; gather context, define, plan, build, verify, review, ship, wrap up. Context is gathered before you're asked anything; the plan is signed off before code; a failed check re-enters the review loop; the session closes by recording memories and archiving the backlog.</p>
      </div>
      <button type="button" class="showcase-zoom"
              data-lightbox="{{ '/imgs/DevBot%20workflow.png' | relative_url }}"
              aria-label="Enlarge the DevBot assignment lifecycle diagram">
        <img src="{{ '/imgs/DevBot%20workflow.png' | relative_url }}"
             width="2016" height="5024"
             alt="The DevBot assignment lifecycle: gather context, define, plan, build, verify, review, ship, then wrap up"
             loading="lazy" decoding="async">
      </button>
    </div>

  </div>
</section>

<section class="section section-alt install-cta">
  <div class="container">
    <div class="hero-install">
      <button type="button" class="hero-install-cmd" id="hero-install-cmd"
              data-install-org="{{ site.install_org | default: 'hgraca' }}"
              data-install-repo="{{ site.install_repo | default: 'dev-bot' }}"
              aria-label="Copy install command">
        <span class="hero-install-cmd-text">$ curl -fsSL https://hgraca.github.io/dev-bot/install.sh | bash -s -- --ssh</span>
        <span class="hero-install-copy-status">
          <svg class="hero-install-copy-icon" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="9" y="9" width="13" height="13" rx="2" ry="2"></rect><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"></path></svg>
          <svg class="hero-install-copy-check" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M2.75 15.0938L9 20.25L21.25 3.75"></path></svg>
        </span>
      </button>
      <span class="optional"><span class="prompt">$</span> optional: adjust `.devbot.global.jsonc`</span><br>
      <span class="prompt">$</span> cd path/to/your-project &amp;&amp; devbot init<br>
      <span class="optional"><span class="prompt">$</span> optional: adjust `.devbot.project.jsonc`, override the global defaults, and do `devbot reinit`</span><br>
      <span class="prompt">$</span> devbot
    </div>
    <div class="hero-actions">
      <a href="{{ '/agents' | relative_url }}" class="btn btn-primary">Read the docs</a>
      <a href="https://github.com/{{ site.install_org | default: 'hgraca' }}/{{ site.install_repo | default: 'dev-bot' }}" class="btn btn-secondary gh-link" target="_blank" rel="noopener">
        <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor"><path d="M12 0c-6.626 0-12 5.373-12 12 0 5.302 3.438 9.8 8.207 11.387.599.111.793-.261.793-.577v-2.234c-3.338.726-4.033-1.416-4.033-1.416-.546-1.387-1.333-1.756-1.333-1.756-1.089-.745.083-.729.083-.729 1.205.084 1.839 1.237 1.839 1.237 1.07 1.834 2.807 1.304 3.492.997.107-.775.418-1.305.762-1.604-2.665-.305-5.467-1.334-5.467-5.931 0-1.311.469-2.381 1.236-3.221-.124-.303-.535-1.524.117-3.176 0 0 1.008-.322 3.301 1.23.957-.266 1.983-.399 3.003-.404 1.02.005 2.047.138 3.006.404 2.291-1.552 3.297-1.23 3.297-1.23.653 1.653.242 2.874.118 3.176.77.84 1.235 1.911 1.235 3.221 0 4.609-2.807 5.624-5.479 5.921.43.372.823 1.102.823 2.222v3.293c0 .319.192.694.801.576 4.765-1.589 8.199-6.086 8.199-11.386 0-6.627-5.373-12-12-12z"/></svg>
        View on GitHub
      </a>
    </div>
  </div>
</section>

<section class="section">
  <div class="container">
    <div class="section-header">
      <h2>Two ways to work</h2>
    </div>
    <div class="feature-grid">
      <div class="feature-card" style="border-color: var(--accent); box-shadow: 0 0 0 1px rgba(108,123,255,.25);">
        <div class="feature-icon">&#x1f91d;</div>
        <h3>DevBot Agent <span class="badge-recommended">Recommended</span></h3>
        <p><strong>Pair programming partner.</strong> Sits alongside you, thinks together, writes together incrementally. Primes context at session start, recalls past decisions, loads the right skills for whatever you're building. <em>Never autonomous — you're always in control.</em></p>
      </div>
      <div class="feature-card">
        <div class="feature-icon">&#x1f465;</div>
        <h3>TeamLead Orchestrator <span class="badge-power">Power User</span></h3>
        <p><strong>Full delegation.</strong> Classifies work, routes to specialized subagents (Architect, Developer, Tester, Reviewer, Critic, PO, Scout, Security). Structured plan&rarr;implement&rarr;review cycles with verified deliverables at every gate.</p>
      </div>
    </div>
  </div>
</section>

<section class="section section-alt">
  <div class="container">
    <div class="section-header">
      <h2>What powers both agents</h2>
      <p>Whether you pair-program or delegate, the same infrastructure works under the hood.</p>
    </div>
    <div class="feature-grid">
      <div class="feature-card">
        <div class="feature-icon">&#x1f9e0;</div>
        <h3>Persistent Memory</h3>
        <p>Decisions, bugs, and patterns survive across sessions and projects. Learnings auto-capture after every commit.</p>
      </div>
      <div class="feature-card">
        <div class="feature-icon">&#x1f4d6;</div>
        <h3>Curated Knowledge Vault</h3>
        <p>Human-readable notes survive model resets &mdash; architecture decisions, product decisions, gotchas, and patterns.</p>
      </div>
      <div class="feature-card">
        <div class="feature-icon">&#x1f504;</div>
        <h3>Autonomously Learns &amp; Recalls</h3>
        <p>Automatically captures decisions, gotchas, and patterns after each session. Recalls relevant learnings when you encounter similar situations.</p>
      </div>
      <div class="feature-card">
        <div class="feature-icon">&#x1f50d;</div>
        <h3>Codebase Understanding</h3>
        <p>Semantic code search and a structural knowledge graph find code by meaning, trace dependencies, and map call graphs.</p>
      </div>
      <div class="feature-card">
        <div class="feature-icon">&#x1f4e6;</div>
        <h3>Extensible Modules</h3>
        <p>Adapt to other harnesses, add third-party agents, commands, skills, and tools from any git repo. One command wires them in.</p>
      </div>
      <div class="feature-card">
        <div class="feature-icon">&#x1f6e1;&#xfe0f;</div>
        <h3>Command Guards</h3>
        <p>Regex-based rules block dangerous bash commands before they execute. Configurable per project.</p>
      </div>
    </div>
  </div>
</section>

<section class="section">
  <div class="container">
    <div class="section-header">
      <h2>Tools under the hood</h2>
      <p>Every tool runs locally. DevBot installs, configures, and manages them all.</p>
    </div>
    <div class="feature-grid">
      <div class="feature-card">
        <h3><a href="{{ '/modules/agentic/graphify' | relative_url }}">Graphify</a></h3>
        <p>Structural knowledge graph auto-built from your codebase. Query file relationships, trace call graphs, detect community boundaries.</p>
      </div>
      <div class="feature-card">
        <h3><a href="{{ '/modules/agentic/opencodebase-index' | relative_url }}">Codebase Index</a></h3>
        <p>Semantic code search &mdash; find functions, classes, and patterns by describing what they do. Embeddings via Ollama.</p>
      </div>
      <div class="feature-card">
        <h3><a href="{{ '/modules/agentic/qmd' | relative_url }}">QMD Knowledge Vault</a></h3>
        <p>Curated knowledge vault with keyword search. Goals, decisions, patterns, and gotchas in human-readable markdown notes.</p>
      </div>
      <div class="feature-card">
        <h3><a href="{{ '/modules/agentic/md-search' | relative_url }}">md-search Semantic Search</a></h3>
        <p>Local-embedding semantic search over a portable SQLite vector index &mdash; no Ollama, no GPU, no embedding server. The default vault engine.</p>
      </div>
      <div class="feature-card">
        <h3><a href="{{ '/modules/agentic/mdctx' | relative_url }}">mdctx Keyword Search</a></h3>
        <p>Zero-ML keyword search over the same vault &mdash; deterministic, offline, git-diffable index. The lightweight keyword alternative.</p>
      </div>
      <div class="feature-card">
        <h3><a href="{{ '/modules/agentic/guards' | relative_url }}">Guards</a></h3>
        <p>Prevent dangerous commands from being executed by agents. Configure regex patterns to block risky operations before they run.</p>
      </div>
      <div class="feature-card">
        <h3><a href="{{ '/hooks' | relative_url }}">Hooks</a></h3>
        <p>OpenCode lifecycle hooks that fire automatically &mdash; format on save, guard dangerous commands, auto-recover from errors.</p>
      </div>
      <div class="feature-card">
        <h3><a href="{{ '/polyrepo-sessions' | relative_url }}">Polyrepo sessions</a></h3>
        <p>Work across many registered projects from one session &mdash; every action resolves the project that owns the files it touches.</p>
      </div>
      <div class="feature-card">
        <h3><a href="{{ '/mcp-config' | relative_url }}">MCP configuration</a></h3>
        <p>Canonical per-module MCP manifests, wired into OpenCode and Claude Code through a shared translator.</p>
      </div>
      <div class="feature-card">
        <h3><a href="{{ '/modules/agentic/agent-communication' | relative_url }}">Agent Communication</a></h3>
        <p>Structured inter-agent protocol with terminal status markers. Orchestrator delegates to specialists with verified deliverables.</p>
      </div>
    </div>
    <div class="hero-actions" style="margin-top: 2.5rem;">
      <a href="{{ '/modules' | relative_url }}" class="btn btn-secondary">See all modules &rarr;</a>
      <a href="{{ '/modules-and-tools' | relative_url }}" class="btn btn-secondary">Modules &amp; Tools Map &rarr;</a>
    </div>
  </div>
</section>

<dialog class="lightbox" aria-label="Enlarged diagram">
  <button type="button" class="lightbox-close" data-lightbox-close aria-label="Close enlarged diagram">&times;</button>
  <img alt="">
</dialog>
