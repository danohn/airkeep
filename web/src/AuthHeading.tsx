import type { ReactNode } from "react";

export function AuthHeading({ title, children }: { title: string; children?: ReactNode }) {
  return <header className="auth-heading">
    <div className="auth-brand">
      <img src="/brand/mark.svg" alt="" />
      <span>Airkeep</span>
    </div>
    <h1>{title}</h1>
    {children && <p>{children}</p>}
  </header>;
}
