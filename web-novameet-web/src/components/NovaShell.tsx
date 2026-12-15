import type { ReactNode } from "react";

// Shared NovaMeet page frame: deep space background, official logo, slogan.
export function NovaShell({ children }: { children: ReactNode }) {
  return (
    <main
      className="relative flex min-h-screen items-center justify-center overflow-hidden px-6 py-16 text-white"
      style={{ background: "#070A14" }}
    >
      <div
        aria-hidden
        className="pointer-events-none absolute inset-0"
        style={{
          background:
            "radial-gradient(60% 45% at 20% 10%, rgba(0,191,255,0.18), transparent 70%), radial-gradient(55% 40% at 85% 90%, rgba(176,38,255,0.22), transparent 70%), radial-gradient(40% 30% at 70% 30%, rgba(255,46,166,0.10), transparent 70%)",
        }}
      />
      <div className="relative w-full max-w-md text-center">
        <img
          src="/novameet-logo.png"
          alt="Logo NovaMeet"
          width={112}
          height={112}
          className="mx-auto mb-6 h-28 w-28 rounded-[28px] shadow-[0_0_60px_rgba(58,123,255,0.45)]"
        />
        <div
          className="rounded-3xl border p-7 backdrop-blur-xl"
          style={{ background: "rgba(16,21,40,0.72)", borderColor: "rgba(154,168,208,0.18)" }}
        >
          {children}
        </div>
        <p className="mt-8 text-xs font-semibold tracking-[0.35em]" style={{ color: "#9AA8D0" }}>
          MEET BEYOND BORDERS
        </p>
      </div>
    </main>
  );
}

export function NovaButton({ href, children, onClick }: { href: string; children: ReactNode; onClick?: () => void }) {
  return (
    <a
      href={href}
      onClick={onClick}
      className="mt-6 inline-flex w-full items-center justify-center rounded-2xl px-5 py-4 text-base font-semibold text-white transition active:scale-[0.98]"
      style={{ background: "linear-gradient(90deg, #00BFFF, #3A7BFF 45%, #B026FF)" }}
    >
      {children}
    </a>
  );
}

export const muted = { color: "#9AA8D0" } as const;
