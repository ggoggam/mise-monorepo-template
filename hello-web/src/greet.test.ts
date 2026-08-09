import { describe, expect, it } from "vitest";

import { greet } from "./greet.js";

describe("greet", () => {
  it("defaults to world", () => {
    expect(greet("")).toBe("hello, world");
  });

  it("uses the given name", () => {
    expect(greet("monorepo")).toBe("hello, monorepo");
  });
});
