# Contributing to jsonapi-docs

Thank you for your interest in contributing to `jsonapi-docs`!

## Code of Conduct

This project adheres to the [Contributor Covenant Code of Conduct](CODE_OF_CONDUCT.md). By participating, you are expected to uphold this code.

## Questions & Proposals

For usage questions, OpenAPI 3.1 / JSON:API schema discussions, or larger feature ideas, please open a thread in [GitHub Discussions](https://github.com/spcbeck/jsonapi-docs/discussions) before opening a pull request.

## Local Setup & Verification

Requires **Crystal `>= 1.16.0, < 2.0.0`**.

```sh
git clone https://github.com/spcbeck/jsonapi-docs.git
cd jsonapi-docs
shards install
crystal spec --order=random
crystal tool format --check
ameba
crystal docs
```

## Guidelines

- **JSON:API v1.1 & OpenAPI 3.1 fidelity:** Emit valid OpenAPI 3.1 (JSON Schema 2020-12) documents aligned with the [JSON:API v1.1 specification](https://jsonapi.org/format/1.1/).
- **Zero-network HTML output:** Keep the built-in HTML documentation page strictly self-contained with zero external CDN requests or inline scripts.
- **Clean code & linting:** Run `crystal tool format` and `ameba` with `0` failures before submitting.

## Pull Request Process

1. Fork the repository and create a branch from `main` (e.g. `feat/short-description` or `fix/short-description`).
2. Follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:`).
3. Ensure `crystal spec`, `crystal tool format --check`, and `ameba` pass locally.
4. Open a pull request against `main` describing the motivation and changes.

## Security Issues

Please report security vulnerabilities privately to `spbeck@gmail.com` rather than opening a public issue.
