import { useEffect, useState } from "react";
import { api } from "./api";

type Relay = { status: "unpaired" | "relay_offline" | "printer_disconnected" | "waiting_for_ams" | "stale_readings" | "connected"; printerID: string | null };
const descriptions: Record<Relay["status"], string> = {
  unpaired: "Add your printer to start receiving AMS readings.",
  relay_offline: "Your relay is offline. Check its power and internet connection.",
  printer_disconnected: "Your relay is online and waiting for your printer. Check the printer address and LAN access code in relay setup.",
  waiting_for_ams: "Your printer is connected. Waiting for AMS readings.",
  stale_readings: "Your printer is connected. Waiting for a fresh AMS reading.",
  connected: "Your printer and AMS are connected.",
};

function useRelayStatus() {
  const [relay, setRelay] = useState<Relay>();
  const [error, setError] = useState("");
  useEffect(() => {
    let active = true;
    async function load() {
      if (document.hidden) return;
      try { const value = await api<Relay>("/v1/relay"); if (active) { setRelay(value); setError(""); } }
      catch (e) { if (active) setError((e as Error).message); }
    }
    void load();
    const timer = setInterval(load, 5000);
    return () => { active = false; clearInterval(timer); };
  }, []);
  return { relay, setRelay, error, setError };
}

export function HostedPrinterPrompt({ openAccount }: { openAccount: () => void }) {
  const { relay, error } = useRelayStatus();
  const unpaired = relay?.status === "unpaired";
  const status = relay?.status === "connected"
    ? "Your printer and AMS are connected. Readings will appear shortly."
    : relay ? descriptions[relay.status] : "Checking your printer connection…";
  return <section className="hosted-setup printer-prompt">
    <h2>{unpaired ? "Connect your printer" : "Printer status"}</h2>
    <p role="status">{error || status}</p>
    <button className="primary" onClick={openAccount}>{unpaired ? "Set up printer" : "Manage printer"}</button>
  </section>;
}

export function HostedSetup() {
  const { relay, setRelay, error, setError } = useRelayStatus();
  const [busy, setBusy] = useState(false);
  const [confirm, setConfirm] = useState<"disconnect" | "replace">();
  const [expanded, setExpanded] = useState(location.pathname === "/setup");
  return <section className="hosted-setup">
    <div className="hosted-setup-heading"><h2>{relay?.status === "unpaired" ? "Add printer" : "Your printer"}</h2>
      {relay && relay.status !== "unpaired" && <button aria-expanded={expanded} onClick={() => setExpanded(!expanded)}>{expanded ? "Hide setup" : "Printer setup"}</button>}</div>
    {relay && <p role="status">{descriptions[relay.status]}</p>}
    {(expanded || relay?.status === "unpaired") && <>
      <h3>Connect your local relay</h3>
      <p>Open a terminal on a computer on your printer’s network.</p>
      <p>With <a href="https://docs.astral.sh/uv/getting-started/installation/" target="_blank" rel="noreferrer">uv installed</a>, run:</p>
      <pre className="relay-command"><code>uvx airkeep</code></pre>
      <p>Open the setup link it prints, choose <strong>Use Airkeep Hosted</strong>, and enter your printer’s address, serial number, and LAN access code.</p>
      <p>Open the pairing link shown by your relay and sign in to this account. Check that its code matches before approving.</p>
      <a className="primary" href="/device">Enter relay pairing code</a>
      <p><a href="https://pypi.org/project/airkeep/" target="_blank" rel="noreferrer">Relay installation instructions</a></p>
      {relay && relay.status !== "unpaired" && <div className="hosted-setup-actions">
        <button disabled={busy} onClick={() => setConfirm("disconnect")}>Disconnect relay</button>
        <button disabled={busy} onClick={() => setConfirm("replace")}>Replace printer</button>
      </div>}
    </>}
    {confirm && <div className="notice">
      <p>{confirm === "replace" ? "Replacing your printer removes its source and stored history. Pair the new printer after confirming." : "Disconnecting stops new readings. Your stored history is kept."}</p>
      <button disabled={busy} onClick={async () => {
        setBusy(true); setError("");
        try {
          await api("/v1/relay" + (confirm === "replace" ? "?replace=true" : ""), { method: "DELETE" });
          setRelay(await api<Relay>("/v1/relay")); setConfirm(undefined);
          window.dispatchEvent(new Event("airkeep:relay-changed"));
        } catch (e) { setError((e as Error).message); }
        finally { setBusy(false); }
      }}>{confirm === "replace" ? "Remove printer and history" : "Disconnect relay"}</button>
      <button disabled={busy} onClick={() => setConfirm(undefined)}>Cancel</button>
    </div>}
    {error && <p className="error" role="alert">{error}</p>}
  </section>;
}
