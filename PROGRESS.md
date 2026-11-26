# PROGRESS

Resume from the first unticked item. Phases: see CLAUDE.md §5.

## Phases
- [x] Phase 0 scaffold
- [x] Phase 1 local (build, tests green, CI green, proof)
- [x] Phase 2 AWS showcase (deploy, cloud proof; Bedrock + CloudFront blocked by account, see DECISIONS)
- [x] Phase 3 destroy + verify-destroyed (ALL CLEAR)
- [x] Phase 4 write-up (docs/PORTFOLIO.md)

## Phase 0
- [x] .gitignore, .gitattributes, .env.example, docs/DECISIONS.md, docs/AI_USAGE.md
- [x] README.md
- [x] CI workflow

## Coverage matrix (SPECS §2)
- [x] Own a key domain: scraper + Shopify import, conversation engine, widget/dashboard
- [x] End-to-end full stack: widget -> Rails BFF -> Go -> Postgres/Redis (trace screenshot)
- [x] Go backend + Rails BFF (tests)
- [x] React TS widget (Zustand) + dashboard (Jotai)
- [x] Microservices: 3 Go services + BFF, service tokens, timeouts
- [x] DB optimisation: HNSW, composite indexes, docs/db-performance.md, Redis cache
- [x] CI/CD: GitHub Actions
- [x] Monitoring: OTel traces, Prometheus, JSON logs
- [x] Security: JWT, merchant scoping, encrypted secrets, CORS allow-list, rate limiting
- [x] Business metric: conversion funnel dashboard
- [x] SSR (Next.js), Jotai/Zustand, observability, docs/AI_USAGE.md
- [x] Voice + chat, recommendations, Shopify integration, scraping engine

## Features (SPECS §5)
- [x] F1 onboarding  - [x] F2 scraper+Shopify  - [x] F3 recommender  - [x] F4 conversation
- [x] F5 widget      - [x] F6 analytics        - [x] F7 observability

## Phase 1 proof (SPECS §9)
- [x] tests/: go, rspec, vitest, Playwright reports
- [x] screenshots 01-onboarding, 02-crawl-progress, 03-products, 04-widget-recommendations, 05-widget-cart, 06-funnel, 07-transcript, 08-jaeger-trace
- [x] logs/agent-tool-calls.log, logs/cache-hits.log, docs/db-performance.md with real EXPLAIN output
- [x] scripts/test-all.sh green; CI green on main; proof/README.md index complete

## Phase 2 proof (SPECS §10)
- [x] screenshots 01-cloud-widget-bedrock, 02-cloud-funnel, 03-xray-trace
- [x] logs/bedrock-converse-sample.json, logs/polly-sample.txt, resources.txt
- [x] tests/playwright-cloud/

## Phase 3 (SPECS §11)
- [x] terraform destroy; verify-destroyed (no ECS cluster, ALB, RDS, ElastiCache, CloudFront, S3 buckets)

## Phase 4
- [x] docs/PORTFOLIO.md, README final, everything pushed

## Definition of done (CLAUDE.md §12)
- [x] Every stack item used in running code
- [x] Phase 1 proof complete, tests green locally + CI
- [x] Phase 2 proof complete
- [x] Phase 3 destroyed + verified
- [x] PORTFOLIO.md + README written, pushed
