# Website

This website is built using [Docusaurus](https://docusaurus.io/), a modern static website generator.

## Installation

```bash
npm install
```

**Note**: feel free to use the package manager of your choice.

## Local Development

```bash
npm run start
```

This command starts a local development server and opens up a browser window. Most changes are reflected live without having to restart the server.

## Build

```bash
npm run build
```

This command generates static content into the `build` directory and can be served using any static contents hosting service.

## Deployment

The site is published to GitHub Pages at <https://oarpy.github.io/flux/> by the `Deploy site` workflow (`.github/workflows/deploy-site.yml`), which runs on every push to `trunk` that touches `website/`, `docs/` or `CHANGELOG.md`, and can also be started by hand. In the repository settings, **Pages → Build and deployment → Source** must be set to **GitHub Actions**.

The site is served under the `/flux/` base URL, so link to pages with `@docusaurus/Link`, resolve static files with `useBaseUrl`, and use relative paths for files referenced from CSS.
