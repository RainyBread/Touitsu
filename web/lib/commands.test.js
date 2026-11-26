const { test } = require("node:test");
const assert = require("node:assert");
const C = require("./commands.js");

const CMDS = [
  { id: "search", label: "聚焦搜索框", keywords: "search focus" },
  { id: "theme", label: "切换深色", keywords: "dark theme" },
  { id: "library", label: "打开词典库", keywords: "library" },
];

test("filterCommands empty returns all", () => {
  assert.equal(C.filterCommands(CMDS, "").length, 3);
});

test("filterCommands matches label/keywords/id", () => {
  assert.deepEqual(C.filterCommands(CMDS, "深色").map((c) => c.id), ["theme"]);
  assert.deepEqual(C.filterCommands(CMDS, "dark").map((c) => c.id), ["theme"]);
  assert.deepEqual(C.filterCommands(CMDS, "lib").map((c) => c.id), ["library"]);
  assert.equal(C.filterCommands(CMDS, "zzz").length, 0);
});

test("moveSelection wraps", () => {
  assert.equal(C.moveSelection(0, 1, 3), 1);
  assert.equal(C.moveSelection(2, 1, 3), 0);
  assert.equal(C.moveSelection(0, -1, 3), 2);
  assert.equal(C.moveSelection(-1, 1, 0), -1);
});