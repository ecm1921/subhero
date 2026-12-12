import { render, screen } from "@testing-library/react";
import { it, expect } from "vitest";
import App from "./App";

it("renderiza o nome da loja", () => {
  render(<App />);
  expect(screen.getByRole("heading", { name: "Subhero" })).toBeInTheDocument();
});
