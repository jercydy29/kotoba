// IncomingMessage's normal `close` event also fires after reading the body.
// Only an aborted request or an unfinished response closing means disconnect.
export function bindRequestCancellation(req, res) {
  const controller = new AbortController();
  const aborted = () => controller.abort();
  const closed = () => { if (!res.writableEnded) controller.abort(); };
  req.once?.("aborted", aborted);
  res.once?.("close", closed);
  if (req.aborted || res.destroyed) controller.abort();
  req.apiAbortSignal = controller.signal;
  return () => {
    req.removeListener?.("aborted", aborted);
    res.removeListener?.("close", closed);
  };
}
