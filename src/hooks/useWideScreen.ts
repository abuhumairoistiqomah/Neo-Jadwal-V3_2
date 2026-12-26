import { useSyncExternalStore } from "react";

const QUERY = "(min-width:768px)";
const subscribe = (changed: () => void) => {
  const media = window.matchMedia(QUERY);
  media.addEventListener("change", changed);
  return () => media.removeEventListener("change", changed);
};

/** Computers and wide tablets; the same limit as the phone rules in index.css. */
export const useWideScreen = () => useSyncExternalStore(subscribe, () => window.matchMedia(QUERY).matches, () => false);
