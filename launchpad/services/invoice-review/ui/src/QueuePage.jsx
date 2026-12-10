import React, { useCallback, useEffect, useMemo, useState } from "react";
import { Button, FileUploaderButton, InlineLoading, Search, Table, TableBody, TableCell, TableHead, TableHeader, TableRow, Tag } from "@carbon/react";
import { ArrowRight } from "@carbon/icons-react";

const STEPS = ["Upload", "Extract", "Review", "Export"];
const STATUS_CLASS = { Pending: "st-pending", Extracting: "st-extracting", "Awaiting review": "st-review", Exported: "st-done", Failed: "st-failed" };

const fmtDate = (iso) => new Date(iso).toLocaleDateString("en-GB", { timeZone: "Europe/Berlin" });
const fmtTime = (iso) => new Date(iso).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit", timeZone: "Europe/Berlin" });

function StageBar({ doc }) {
  const cls = STATUS_CLASS[doc.status];
  return (
    <div className="stage">
      <div className="stage-label">{doc.stage}</div>
      <div className="stage-bar" role="img" aria-label={`Step ${doc.stageStep} of ${STEPS.length}: ${doc.stage}`}>
        {STEPS.map((s, i) => (
          <span key={s} className={i < doc.stageStep ? `seg on ${cls}` : "seg"} />
        ))}
      </div>
      {doc.source && <div className="stage-source">{doc.source}</div>}
    </div>
  );
}

function Status({ doc }) {
  const { status } = doc;
  if (status === "Extracting") return <InlineLoading description={doc.detail || "Extracting"} status="active" />;
  return (
    <span className="status" title={doc.error || undefined}>
      <span className={`dot ${STATUS_CLASS[status]}`} />
      {status === "Pending" ? "\u2013 Pending" : status}
    </span>
  );
}

export default function QueuePage() {
  const [docs, setDocs] = useState(null);
  const [error, setError] = useState(null);
  const [q, setQ] = useState("");
  const [uploads, setUploads] = useState(false);
  const [msg, setMsg] = useState(null);

  const load = useCallback(
    () =>
      fetch("api/documents")
        .then((r) => r.json())
        .then((d) => { setDocs(d); setError(null); })
        .catch((e) => setError(String(e))),
    [],
  );

  useEffect(() => {
    load();
    fetch("api/info").then((r) => r.json()).then((i) => setUploads(Boolean(i.uploadsEnabled))).catch(() => {});
    const t = setInterval(load, 3000); // uploaded rows change state while Digitize and Extract run
    return () => clearInterval(t);
  }, [load]);

  const upload = async (e) => {
    const files = Array.from(e.target.files || []);
    setMsg(null);
    for (const f of files) {
      const r = await fetch(`api/documents?name=${encodeURIComponent(f.name)}`, { method: "POST", headers: { "Content-Type": "application/pdf" }, body: f });
      if (!r.ok) setMsg(`${f.name}: ${(await r.json().catch(() => ({}))).error || `HTTP ${r.status}`}`);
    }
    load();
  };

  const shown = useMemo(() => (docs || []).filter((d) => d.name.toLowerCase().includes(q.toLowerCase())), [docs, q]);

  return (
    <>
      <h1 className="page-title">Extraction queue</h1>
      <p className="page-intro">
        Review information extracted from documents. Verify the extracted fields against the source document, then approve to
        export the record to your environment.
      </p>
      <div className="panel">
        {uploads && (
          <div className="upload-row">
            <FileUploaderButton labelText="Upload invoice (PDF)" buttonKind="primary" size="md" accept={[".pdf"]} multiple disableLabelChanges onChange={upload} />
            <span className="muted">Each PDF is digitized and extracted for real, one at a time (about a minute each on CPU). The 7 rows tagged Sample are demo data.</span>
          </div>
        )}
        {msg && <p className="error">{msg}</p>}
        <Search size="lg" labelText="Search extraction queue" placeholder="Search extraction queue" value={q} onChange={(e) => setQ(e.target.value)} />
        {error && <p className="error">Could not load the queue: {error}</p>}
        {!docs && !error && <InlineLoading description="Loading queue" />}
        {docs && (
          <Table aria-label="Extraction queue">
            <TableHead>
              <TableRow>
                <TableHeader>Document name</TableHeader>
                <TableHeader>Status</TableHeader>
                <TableHeader>Date received</TableHeader>
                <TableHeader>Process stage</TableHeader>
                <TableHeader />
              </TableRow>
            </TableHead>
            <TableBody>
              {shown.map((d) => (
                <TableRow key={d.id}>
                  <TableCell>
                    {d.name} {d.sample && <Tag size="sm" type="gray">Sample</Tag>}
                    {d.error && <div className="error muted">{d.error}</div>}
                  </TableCell>
                  <TableCell><Status doc={d} /></TableCell>
                  <TableCell>
                    <div>{fmtDate(d.received)}</div>
                    <div className="muted">{fmtTime(d.received)}</div>
                  </TableCell>
                  <TableCell><StageBar doc={d} /></TableCell>
                  <TableCell className="action">
                    {(d.status === "Awaiting review" || d.status === "Exported") && (
                      <Button kind="tertiary" size="sm" renderIcon={ArrowRight} href={`#/review/${d.id}`}>
                        {d.status === "Exported" ? "View" : "Review"}
                      </Button>
                    )}
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )}
      </div>
    </>
  );
}

