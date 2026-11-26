import { redirect } from "next/navigation";

export default function Home() {
  redirect("/dashboard"); // the dashboard page bounces to /login when there is no session
}
