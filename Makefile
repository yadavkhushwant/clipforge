.PHONY: backend-install backend-lint backend-test backend-run backend-docker \
        app-deps app-codegen app-analyze app-test check

PYTHON ?= python
BACKEND_DIR := backend
APP_DIR := app

backend-install:
	cd $(BACKEND_DIR) && uv venv && uv pip install -e ".[dev]"

backend-lint:
	cd $(BACKEND_DIR) && ruff check app tests

backend-test:
	cd $(BACKEND_DIR) && pytest

backend-run:
	cd $(BACKEND_DIR) && uvicorn app.main:app --reload --host 0.0.0.0 --port 8000

backend-docker:
	cd $(BACKEND_DIR) && docker compose up --build

app-deps:
	cd $(APP_DIR) && flutter pub get

app-codegen:
	cd $(APP_DIR) && dart run build_runner build --force-jit

app-analyze:
	cd $(APP_DIR) && flutter analyze

app-test:
	cd $(APP_DIR) && flutter test

check: backend-lint backend-test app-analyze app-test
