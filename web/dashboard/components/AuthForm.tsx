"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { call } from "@/lib/client";

export function AuthForm({ mode }: { mode: "login" | "signup" }) {
  const router = useRouter();
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    setBusy(true);
    setError("");
    try {
      await call("POST", `/api/auth/${mode}`, {
        email: f.get("email"),
        password: f.get("password"),
        merchant_name: f.get("merchant_name"),
      });
      router.push(mode === "signup" ? "/onboarding" : "/dashboard");
      router.refresh();
    } catch (err) {
      setError((err as Error).message);
      setBusy(false);
    }
  }

  return (
    <form className="panel auth" onSubmit={submit}>
      <h1>{mode === "signup" ? "Create your account" : "Log in"}</h1>
      {mode === "signup" && (
        <>
          <label htmlFor="merchant_name">Shop name</label>
          <input id="merchant_name" name="merchant_name" required defaultValue="Demo Outdoor Shop" />
        </>
      )}
      <label htmlFor="email">Email</label>
      <input id="email" name="email" type="email" required />
      <label htmlFor="password">Password (8+ characters)</label>
      <input id="password" name="password" type="password" minLength={8} required />
      {error && <p className="err" role="alert">{error}</p>}
      <p>
        <button className="primary" disabled={busy}>{mode === "signup" ? "Sign up" : "Log in"}</button>
      </p>
      <p>
        {mode === "signup" ? <Link href="/login">Already have an account?</Link> : <Link href="/signup">Create an account</Link>}
      </p>
    </form>
  );
}
