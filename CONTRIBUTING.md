# Contributing

Thanks for helping! The fastest way in:

```bash
git clone https://github.com/aminshahsaheb/notchly.git
cd notchly
bash Scripts/build.sh --launch      # builds build/Notchly.app and opens it
```

You need macOS 14+ and the Xcode Command Line Tools (`xcode-select --install`). There are no dependencies.

## Ground rules

- Keep it dependency-free: SwiftUI + AppKit only.
- Match the existing design language: one palette (`DS`), one corner/spacing grid, spring animations,
  light on black. If you change the look, attach a screenshot or recording to the PR.
- Read [`Docs/ARCHITECTURE.md`](Docs/ARCHITECTURE.md) first — it explains the few non-obvious decisions
  (window level, non-activating panel, event-driven hover) that are easy to break.

## Releasing (maintainers)

```bash
bash Scripts/release.sh 1.1.0
```

That commits, bumps `VERSION`, tags `v1.1.0` and pushes. GitHub Actions builds a universal app and publishes
`Notchly.zip` and a `.dmg` as the **latest release**. Every installed copy checks the latest release,
shows a notification and a dot on the notch's gear, and can update itself in one click.
