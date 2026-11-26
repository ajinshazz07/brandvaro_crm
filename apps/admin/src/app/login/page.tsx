import type { Metadata } from "next";
import Link from "next/link";
import { LoginForm } from "./LoginForm";

export const metadata: Metadata = { title: "Sign in" };

export default function LoginPage() {
  return (
    <main className="flex min-h-screen items-center justify-center p-4">
      <div className="w-full max-w-sm rounded-lg border border-slate-200 bg-white p-8">
        <h1 className="mb-6 text-center text-xl font-bold">Auto Lead Pro</h1>
        <LoginForm />
        <Link href="/" className="mt-4 block text-center text-xs text-slate-500 underline">Preview the console without signing in</Link>
      </div>
    </main>
  );
}
