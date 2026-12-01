// @vitest-environment happy-dom
import { StrictMode } from "react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, cleanup, fireEvent, render, screen } from "@testing-library/react";
import { api } from "./api";
import { AccountLogin } from "./AccountAuth";
import { App } from "./App";
import { HostedAccountFlow } from "./HostedAccounts";
vi.mock("./api", async () => ({ ...(await vi.importActual("./api")), api: vi.fn() }));
const request = vi.mocked(api);
beforeEach(() => request.mockResolvedValue({}));
afterEach(() => { cleanup(); vi.clearAllMocks(); history.replaceState(null, "", "/"); });
describe("hosted account links", () => {
  it("shows an explicit closed signup page with the privacy notice", () => {
    history.replaceState(null, "", "/signup");
    render(<HostedAccountFlow publicSignup={false} />);
    expect(screen.getByRole("heading", { name: "Public signup is closed" })).toBeTruthy();
    expect(screen.getByRole("link", { name: "Privacy notice" }).getAttribute("href")).toBe("https://airkeep.io/privacy/");
    expect(screen.queryByLabelText("Email address")).toBeNull();
    expect(request).not.toHaveBeenCalled();
  });
  it.each(["/signup/complete", "/reset-password"])("keeps the one-use token across StrictMode renders at %s", async (path) => {
    history.replaceState(null, "", path + "#token=" + "s".repeat(43));
    render(<StrictMode><HostedAccountFlow /></StrictMode>);
    expect(location.hash).toBe("");
    fireEvent.change(screen.getByLabelText("New password"), { target: { value: "a long new password" } });
    fireEvent.change(screen.getByLabelText("Confirm password"), { target: { value: "a long new password" } });
    fireEvent.click(screen.getByRole("button", { name: "Set password" }));
    await screen.findByRole("heading", { name: "Your password is set" });
    expect(request).toHaveBeenCalledWith(path === "/signup/complete" ? "/auth/signup/complete" : "/auth/password/reset", {
      method: "POST", body: JSON.stringify({ token: "s".repeat(43), password: "a long new password" }),
    });
  });
  it("shows a recovery link for a completion URL without a token", () => {
    history.replaceState(null, "", "/reset-password");
    render(<HostedAccountFlow />);
    expect(screen.getByRole("link", { name: "Request a fresh email link" }).getAttribute("href")).toBe("/forgot-password");
    expect(screen.queryByRole("button", { name: "Set password" })).toBeNull();
  });
});

it("keeps Hosted signup in the native sign-in window and offers email code autofill", async () => {
  const transaction = "t".repeat(43);
  const challenge = "c".repeat(43);
  history.replaceState(null, "", "/connect?transaction=" + transaction);
  request.mockImplementation(async (path) => {
    if (path === "/auth/session") return { hosted: true, public_signup: true };
    if (path === "/auth/signup/code") return { challenge };
    return {};
  });
  render(<AccountLogin native />);
  fireEvent.click(await screen.findByRole("button", { name: "Create an account" }));
  fireEvent.change(screen.getByLabelText("Email address"), { target: { value: "test@example.com" } });
  fireEvent.click(screen.getByRole("button", { name: "Email verification code" }));
  const code = await screen.findByLabelText("Email verification code");
  expect(location.pathname).toBe("/connect");
  expect(code.getAttribute("autocomplete")).toBe("one-time-code");
  expect(request).toHaveBeenCalledWith("/auth/signup/code", {
    method: "POST", body: JSON.stringify({ email: "test@example.com", transaction }),
  });
  fireEvent.click(screen.getByRole("button", { name: "Resend code" }));
  expect(request).toHaveBeenCalledWith("/auth/signup/code", {
    method: "POST", body: JSON.stringify({ email: "test@example.com", challenge, transaction }),
  });
  await screen.findByRole("button", { name: "Verify and create account" });
  fireEvent.change(code, { target: { value: "012345" } });
  fireEvent.change(screen.getByLabelText("New password"), { target: { value: "a long signup password" } });
  fireEvent.change(screen.getByLabelText("Confirm password"), { target: { value: "a long signup password" } });
  fireEvent.click(screen.getByRole("button", { name: "Verify and create account" }));
  await screen.findByRole("heading", { name: "Your account is ready" });
  expect(request).toHaveBeenCalledWith("/auth/signup/code/complete", {
    method: "POST", body: JSON.stringify({ challenge, code: "012345", password: "a long signup password" }),
  });
});


it("shows hosted sign-in again when the OAuth callback has expired", async () => {
  history.replaceState(null, "", "/auth/callback?code=expired");
  request.mockResolvedValue({ authenticated: false, configured: true, mode: "oauth", hosted: true });
  render(<App />);
  await screen.findByText("Start sign-in again.");
  expect(screen.getByLabelText("Email address")).toBeTruthy();
});

it("opens the hosted deletion form directly and confirms deletion", async () => {
  history.replaceState(null, "", "/account/delete");
  request.mockImplementation(async (path) => {
    if (path === "/auth/session") return { authenticated: true, configured: true, mode: "oauth", hosted: true };
    if (path === "/auth/security") return { totp_enabled: true };
    return {};
  });
  render(<App />);
  fireEvent.click(await screen.findByRole("button", { name: "Delete my account" }));
  fireEvent.change(screen.getByLabelText("Current password"), { target: { value: "a disposable password" } });
  fireEvent.change(screen.getByLabelText("Authenticator or recovery code"), { target: { value: "123456" } });
  fireEvent.change(screen.getByLabelText("Type DELETE to confirm"), { target: { value: "DELETE" } });
  fireEvent.click(screen.getByRole("button", { name: "Permanently delete account" }));
  await screen.findByRole("heading", { name: "Account deleted" });
  expect(request).toHaveBeenCalledWith("/auth/account", {
    method: "DELETE",
    body: JSON.stringify({ password: "a disposable password", confirmation: "DELETE", verification_code: "123456" }),
  });
  expect(request).not.toHaveBeenCalledWith("/v1/snapshot");
});

describe("hosted printer setup", () => {
  function useDashboard(printerConnected: boolean) {
    request.mockImplementation(async (path) => {
      if (path === "/auth/session") return { authenticated: true, configured: true, mode: "oauth", hosted: true };
      if (path === "/v1/snapshot") return {
        readings: printerConnected ? [{ amsID: "2", humidity: 31, observedAt: Date.now() / 1000 }] : [],
        printerConnected,
      };
      if (path === "/v1/relay") return { status: printerConnected ? "connected" : "unpaired" };
      if (path === "/v2/alerts" || path === "/auth/grants") return [];
      if (path === "/auth/security") return { totp_enabled: false, passkeys: [] };
      if (path?.startsWith("/v2/history")) return { series: [] };
      return {};
    });
  }

  it("shows a setup prompt before the first reading and keeps pairing in My account", async () => {
    useDashboard(false);
    render(<App />);
    const setup = await screen.findByRole("button", { name: "Set up printer" });
    expect(screen.queryByRole("combobox", { name: "AMS" })).toBeNull();
    expect(screen.queryByRole("heading", { name: "Relative humidity" })).toBeNull();
    expect(screen.queryByRole("link", { name: "Enter relay pairing code" })).toBeNull();
    fireEvent.click(setup);
    await screen.findByRole("heading", { name: "My account" });
    expect((await screen.findByRole("link", { name: "Enter relay pairing code" })).getAttribute("href")).toBe("/device");
  });

  it("selects the first detected AMS and keeps connected printer management off Overview", async () => {
    useDashboard(true);
    render(<App />);
    const selector = await screen.findByRole<HTMLSelectElement>("combobox", { name: "AMS" });
    expect(selector.value).toBe("2");
    expect(screen.queryByRole("option", { name: "AMS 1" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Printer setup" })).toBeNull();
  });

  it("opens printer management from existing /setup links", async () => {
    history.replaceState(null, "", "/setup");
    useDashboard(true);
    render(<App />);
    await screen.findByRole("heading", { name: "My account" });
    expect(await screen.findByRole("button", { name: "Disconnect relay" })).toBeTruthy();
    expect(screen.getByRole("button", { name: "Replace printer" })).toBeTruthy();
  });

  it("records browser activity on open and interaction without renewing during polling", async () => {
    vi.useFakeTimers({ toFake: ["Date", "setInterval", "clearInterval"] });
    const visibility = vi.spyOn(document, "hidden", "get").mockReturnValue(false);
    const activity = () => request.mock.calls.filter(([path]) => path === "/auth/session/activity");
    try {
      useDashboard(true);
      render(<App />);
      await screen.findByRole("combobox", { name: "AMS" });
      expect(activity()).toEqual([["/auth/session/activity", { method: "POST" }]]);

      await act(async () => { await vi.advanceTimersByTimeAsync(65_000); });
      expect(request.mock.calls.filter(([path]) => path === "/auth/session").length).toBeGreaterThan(2);
      expect(activity()).toHaveLength(1);

      visibility.mockReturnValue(true);
      fireEvent.keyDown(window, { key: "Tab" });
      expect(activity()).toHaveLength(1);
      visibility.mockReturnValue(false);
      fireEvent.focus(window);
      fireEvent.keyDown(window, { key: "Tab" });
      expect(activity()).toHaveLength(2);
    } finally {
      visibility.mockRestore();
      vi.useRealTimers();
    }
  });
});
