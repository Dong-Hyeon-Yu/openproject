---
paths:
  - "lib/api/**"
  - "modules/*/lib/api/**"
  - "modules/*/app/controllers/api/**"
  - "docs/api/apiv3/**"
  - "frontend/src/app/core/apiv3/**"
---

# API v3 changes

- API v3 is public. The Angular frontend, hocuspocus, the XWiki project-management extension and external scripts consume it. Removing, renaming or retyping a field is a breaking change.
- The app serves `docs/api/apiv3/openapi-spec.yml` at `/api/v3/spec.json`. Change the spec in the same change as the endpoint or representer.
- Modules add endpoints and response fields with `add_api_endpoint` and `extend_api_response`. Search `modules/**` for the resource before changing a core representer.
- Update the matching specs under `spec/requests/api/v3/` and `spec/lib/api/v3/`.
- Contract details and the frontend → endpoint mapping: `docs/inhouse/api-contracts.md`.
