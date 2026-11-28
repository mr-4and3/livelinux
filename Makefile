all: safe-stick

.PHONY: safe-stick release-bundle patch-version minor-version major-version
safe-stick:
	cd safe-stick && PATH="$(HOME)/.cargo/bin:$$PATH" cargo build --release

patch-version:
	./version.sh patch
minor-version:
	./version.sh minor
major-version:
	./version.sh major

# Release bundle - check that we are on main branch and working tree is clean, then build the release bundle in a Docker container.
release-bundle_check_git:
	@set -eu; \
	branch="$$(git branch --show-current)"; \
	if [ "$$branch" != "main" ]; then \
		echo "release-bundle must be run on main (current branch: $${branch:-detached HEAD})." >&2; \
		exit 1; \
	fi 
	@if [ -n "$$(git status --porcelain --untracked-files=normal)" ]; then \
		echo "release-bundle requires a clean working tree; commit or remove all changes first:" >&2; \
		git status --short >&2; \
		exit 1; \
	fi

release-bundle_check_docker:
	@set -eu; \
	if ! command -v docker >/dev/null 2>&1; then \
		echo "Docker is required to build the portable release bundle." >&2; \
		exit 1; \
	fi 

release-bundle: release-bundle_check_git release-bundle_check_docker
	@set -eu; \
	if docker info >/dev/null 2>&1; then \
		docker_cmd() { docker "$$@"; }; \
	else \
		echo "Docker access denied for this user; retrying through sudo." >&2; \
		docker_cmd() { sudo -A docker "$$@"; }; \
	fi; \
	bundle_dir="$$(mktemp -d)"; \
<<<<<<< HEAD
	trap 'rm -rf "$$bundle_dir"' EXIT; \
	version="$$(sed -n 's/^version = "\([^"]*\)"/\1/p' safe-stick/Cargo.toml)"; \
	if [ -z "$$version" ]; then \
		echo "Could not read the Safe Stick version from safe-stick/Cargo.toml." >&2; \
		exit 1; \
	fi; \
	archive="dist/safe-stick-$$version.tar.gz"; \
	mkdir -p "$$bundle_dir/safe-stick"; \
	install -m 0755 safe-stick/target/release/safe-stick "$$bundle_dir/safe-stick/safe-stick"; \
	cp README.md License.txt "$$bundle_dir/safe-stick/"; \
	git ls-files -z -- scripts | tar --null -T - -cf - | tar -xf - -C "$$bundle_dir/safe-stick"; \
	mkdir -p dist; \
	tar -czf "$$archive" -C "$$bundle_dir" safe-stick; \
	echo "Created $$archive"
=======
	container_id=""; \
	trap 'if [ -n "$$container_id" ]; then docker_cmd rm -f "$$container_id" >/dev/null 2>&1 || true; fi; rm -rf "$$bundle_dir"' EXIT; \
	docker_cmd build -f safe-stick/Dockerfile.release -t safe-stick-release-builder safe-stick; \
	container_id="$$(docker_cmd create \
		-v safe-stick-release-registry:/root/.cargo/registry \
		-v safe-stick-release-target:/tmp/safe-stick-target \
		-v "$(CURDIR):/source:ro" \
		-w /source \
		safe-stick-release-builder \
		bash safe-stick/package-release.sh /output)"; \
	docker_cmd start --attach "$$container_id"; \
	docker_cmd cp "$$container_id:/output/." "$$bundle_dir/"; \
	docker_cmd rm "$$container_id" >/dev/null; \
	container_id=""; \
	mkdir -p dist; \
	cp "$$bundle_dir"/* dist/; \
	printf 'Created release artifacts in dist/:\n'; \
	find dist -maxdepth 1 -type f -name 'safe-stick-*' -printf '  %f\n'
>>>>>>> 0a71c22 (Bugfixes for release)
