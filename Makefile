dockers_dir := dockers
build_dockerfile := $(dockers_dir)/Dockerfile.compile
release_dockerfile := $(dockers_dir)/Dockerfile.release
output_dir := out/Default
target_dir := target
target_lib_dir := $(target_dir)/lib
target_bin_dir := $(target_dir)/bin
target_pylib_dir := $(target_dir)/pylib

compile_docker := alphartc-qldl-compile
release_docker := alphartc-qldl

host_workdir := `pwd`
docker_homedir := /app/AlphaRTC/
docker_workdir := $(docker_homedir)

docker_flags := --rm -v $(host_workdir):$(docker_homedir) -w $(docker_workdir)
gn_flags := --args='is_debug=false'

all: init sync app release

init:
	docker build dockers --build-arg UID=$(shell id -u) --build-arg GUID=$(shell id -g) -f $(build_dockerfile) -t $(compile_docker)

release:
	docker build $(target_dir) -f $(release_dockerfile) -t $(release_docker)

publish: app release
	tmp="$$(mktemp -d)" && trap 'rm -rf "$$tmp"' EXIT && \
	docker save $(release_docker) | gzip > "$$tmp/$(release_docker).tar.gz" && \
	git fetch -q --tags origin && \
	day="$$(date +%Y%m%d)" && \
	tag="$$day.$$(( $$(git tag -l "$$day.*" | wc -l) + 1 ))" && \
	prev="$$(git describe --tags --abbrev=0 HEAD^ 2>/dev/null || echo 0c46a7a)" && \
	gh release create "$$tag" "$$tmp/$(release_docker).tar.gz" --repo "$$(git remote get-url origin)" \
		--target "$$(git rev-parse HEAD)" --title alphartc \
		--notes "$$(printf '## Changes for QLDL:\n\n%s\n\nThis list of changes was auto generated.' \
			"$$(git log --format='* %H %s' "$$prev..HEAD")")"

sync:
	docker run $(docker_flags) $(compile_docker) \
		make docker-$@ \
		output_dir=$(output_dir) \
		gn_flags=$(gn_flags)

app: peerconnection_serverless

peerconnection_serverless:
	docker run $(docker_flags) $(compile_docker) \
		make docker-$@ \
		output_dir=$(output_dir) \
		target_lib_dir=$(target_lib_dir) \
		target_bin_dir=$(target_bin_dir) \
		target_pylib_dir=$(target_pylib_dir)

# Docker internal command

docker-sync:
	gclient sync
	mv -fvn src/* .
	rm -rf src
	gn gen $(output_dir) $(gn_flags)

docker-app: docker-peerconnection_serverless

docker-peerconnection_serverless:
	ninja -C $(output_dir) peerconnection_serverless

	mkdir -p $(target_lib_dir)
	cp modules/third_party/onnxinfer/lib/*.so $(target_lib_dir)
	cp modules/third_party/onnxinfer/lib/*.so.* $(target_lib_dir)

	mkdir -p $(target_bin_dir)
	cp $(output_dir)/peerconnection_serverless $(target_bin_dir)/peerconnection_serverless.origin
	cp examples/peerconnection/serverless/peerconnection_serverless $(target_bin_dir)

	mkdir -p $(target_pylib_dir)
	cp modules/third_party/cmdinfer/*.py $(target_pylib_dir)/
