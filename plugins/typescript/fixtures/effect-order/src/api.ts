export const api = {
  quote: (log: string[], first: number, second: number): Promise<number> => {
    log.push("M");
    return Promise.resolve(first * 2 + second);
  },
};
