// Module worker: turns a reservation window into whole minutes, rounded up.

export interface WorkerRequest {
  id: string;
  startsAt: string;
  endsAt: string;
}

export interface WorkerReply {
  id: string;
  minutes?: number;
  error?: string;
}

self.onmessage = (event: MessageEvent<WorkerRequest>) => {
  const { id, startsAt, endsAt } = event.data;
  try {
    const minutes = Math.ceil((Date.parse(endsAt) - Date.parse(startsAt)) / 60000);
    if (!Number.isFinite(minutes)) {
      throw new Error("bad window");
    }
    self.postMessage({ id, minutes } satisfies WorkerReply);
  } catch (err) {
    self.postMessage({ id, error: String(err) } satisfies WorkerReply);
  }
};
