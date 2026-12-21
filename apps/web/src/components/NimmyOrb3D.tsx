"use client";

import { useSyncExternalStore, type Ref } from "react";
import PurpleCompanionView, { type PurpleCompanionViewHandle } from "@/components/PurpleCompanionView";
import { DEFAULT_HYDRO_STUDIO_CONFIG, readHydroStudioConfig, subscribeHydroStudioConfig } from "@/lib/hydroStudioConfig";
import type { OrbState } from "@/lib/orbState";

const getServerSnapshot = () => DEFAULT_HYDRO_STUDIO_CONFIG;

/** HUD integration; the former procedural orb is now the uploaded purple model. */
export default function NimmyOrb3D({
  state, audioLevel, powerSave, motionEnabled = true, className = "", ref,
}: {
  state: OrbState;
  audioLevel?: number;
  powerSave?: boolean;
  motionEnabled?: boolean;
  className?: string;
  ref?: Ref<PurpleCompanionViewHandle>;
}) {
  const studio = useSyncExternalStore(subscribeHydroStudioConfig, readHydroStudioConfig, getServerSnapshot);
  return (
    <PurpleCompanionView
      ref={ref}
      state={state}
      audioLevel={audioLevel}
      powerSave={powerSave || studio.batterySaver}
      motionEnabled={motionEnabled && !studio.sleepMode}
      controls={false}
      className={`relative h-full w-full ${className}`}
    />
  );
}
