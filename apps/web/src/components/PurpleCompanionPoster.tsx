import Image from "next/image";
import { PURPLE_COMPANION_AVATAR, PURPLE_COMPANION_POSTER } from "@/lib/orbState";

/** The actual uploaded model, rendered once as an image for small surfaces. */
export default function PurpleCompanionPoster({
  portrait = false,
  className = "",
  alt = "Nimmy, your purple AI companion",
}: { portrait?: boolean; className?: string; alt?: string }) {
  return (
    <Image
      src={portrait ? PURPLE_COMPANION_AVATAR : PURPLE_COMPANION_POSTER}
      width={portrait ? 512 : 768}
      height={portrait ? 512 : 1024}
      alt={alt}
      draggable={false}
      unoptimized
      className={`h-full w-full object-contain select-none ${className}`}
    />
  );
}
