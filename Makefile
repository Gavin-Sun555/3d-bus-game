APP_NAME := busgame3d
PROJECT_DIR := $(CURDIR)

.PHONY: build run demo editor check test clean

## build: 默认目标，校验脚本与着色器并生成可执行启动器（不自动运行游戏）
build: data/seattle_expanded.json data/bus_models.json
	godot --headless --path . --import
	@out=$$(godot --headless --path . --quit 2>&1); \
	echo "$$out"; \
	if echo "$$out" | grep -q "SCRIPT ERROR:"; then exit 1; fi
	cc -O2 -Wall -Wextra -DPROJECT_DIR='"$(PROJECT_DIR)"' tools/launcher.c -o $(APP_NAME)
	@echo "Build complete -> ./$(APP_NAME) (run 'make run' or './$(APP_NAME)' to start)"

## run: 编译并启动游戏（进入主页）
run: build
	./$(APP_NAME)

## demo: 编译并直接进入西雅图示例公交线网试驾
demo: build
	./$(APP_NAME) --map seattle --demo

## editor: 用 Godot 4 编辑器打开项目
editor:
	godot --editor --path .

## check: 无头静态编译与资源导入检查
check:
	godot --headless --path . --import
	godot --headless --path . --quit

## test: 运行发布准入自动化测试套件（Release Qualification）
test: build
	godot --headless --path . --script res://tests/release_qualification.gd

## clean: 清理编译产物
clean:
	rm -f $(APP_NAME)
