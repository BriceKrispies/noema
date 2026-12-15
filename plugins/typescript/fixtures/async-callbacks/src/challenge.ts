export async function pairTotal(n: number): Promise<number> {
  const [left, right] = await Promise.all([Promise.resolve(n), Promise.resolve(n + 1)]);
  return left + right;
}

export async function tickets(values: number[]): Promise<number[]> {
  let issued = 0;
  let resumed = 0;
  const jobs = values.map(async value => {
    const ticket = ++issued;
    await 0;
    return ticket * 100 + issued * 10 + ++resumed + value;
  });
  return Promise.all(jobs);
}

export async function checkedBatch(values: number[]): Promise<number[]> {
  const trace: number[] = [];
  const jobs = values.map(async value => {
    if (value === 0) {
      trace.push(0);
      return -1;
    }
    await 0;
    if (value < 0) throw value;
    trace.push(value);
    return value * 2;
  });
  const results = await Promise.all(jobs.map(job => job.catch((reason: number) => {
    trace.push(100 - reason);
    return reason;
  })));
  return trace.concat(results);
}

export async function finishOrder(values: number[]): Promise<number[]> {
  const arrived: number[] = [];
  const results = await Promise.all(values.map(async value => {
    if (value % 2 === 0) await 0;
    await 0;
    arrived.push(value);
    return value + 1;
  }));
  return arrived.concat(results);
}

export async function runningTotals(values: number[]): Promise<number[]> {
  const seen: number[] = [];
  const last = await values.reduce(async (previous, value) => {
    const sum = await previous;
    seen.push(sum);
    return sum + value;
  }, Promise.resolve(0));
  seen.push(last);
  return seen;
}

export async function changeConversion(n: number): Promise<number[]> {
  let convert = (value: number) => value + 1;
  const jobs = [n, n + 1].map(async value => {
    const saved = convert;
    await 0;
    return saved(value) + convert(value);
  });
  convert = value => 2 * value;
  return Promise.all(jobs);
}

export async function rejectedBatch(): Promise<number[]> {
  const trace: number[] = [];
  const jobs = [1, 2].map(async value => {
    try {
      if (value === 1) await 0;
      await 0;
      throw value;
    } finally {
      trace.push(value);
    }
  });
  try {
    await Promise.all(jobs);
  } catch (reason) {
    if (typeof reason === "number") trace.push(10 + reason);
  }
  return trace;
}

export async function delayedScale(values: number[]): Promise<number[]> {
  const scale = async (x: number) => {
    await Promise.resolve(0);
    return 3 * x;
  };
  const jobs = values.map(scale);
  return await Promise.all(jobs);
}
