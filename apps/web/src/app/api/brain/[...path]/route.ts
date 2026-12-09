import { NextRequest, NextResponse } from "next/server";

const AI_BRAIN_TARGET = (
  process.env.AI_BRAIN_INTERNAL_URL ||
  process.env.NEXT_PUBLIC_AI_BRAIN_URL ||
  "http://127.0.0.1:8000"
).replace(/\/+$/, "");

async function proxyRequest(
  req: NextRequest,
  context: { params: Promise<{ path: string[] }> }
) {
  const { path } = await context.params;
  const subPath = path.map(encodeURIComponent).join("/");
  const search = req.nextUrl.search || "";
  const targetUrl = `${AI_BRAIN_TARGET}/${subPath}${search}`;

  const forwardHeaders = new Headers();
  const contentType = req.headers.get("content-type");
  if (contentType) forwardHeaders.set("content-type", contentType);
  const deviceId = req.headers.get("x-nimmy-device-id");
  if (deviceId) forwardHeaders.set("x-nimmy-device-id", deviceId);
  const auth = req.headers.get("authorization");
  if (auth) forwardHeaders.set("authorization", auth);

  const method = req.method.toUpperCase();
  const body =
    method === "GET" || method === "HEAD" ? undefined : await req.arrayBuffer();

  try {
    const upstream = await fetch(targetUrl, {
      method,
      headers: forwardHeaders,
      body,
      signal: AbortSignal.timeout(20000),
    });

    const respHeaders = new Headers();
    const respType = upstream.headers.get("content-type");
    if (respType) respHeaders.set("content-type", respType);

    const buf = await upstream.arrayBuffer();
    return new NextResponse(buf, {
      status: upstream.status,
      headers: respHeaders,
    });
  } catch (err: unknown) {
    const detail = err instanceof Error ? err.message : "AI Brain unreachable";
    return NextResponse.json(
      { detail: { code: "upstream_unreachable", message: detail } },
      { status: 502 }
    );
  }
}

export async function GET(
  req: NextRequest,
  context: { params: Promise<{ path: string[] }> }
) {
  return proxyRequest(req, context);
}

export async function POST(
  req: NextRequest,
  context: { params: Promise<{ path: string[] }> }
) {
  return proxyRequest(req, context);
}

export async function PATCH(
  req: NextRequest,
  context: { params: Promise<{ path: string[] }> }
) {
  return proxyRequest(req, context);
}

export async function PUT(
  req: NextRequest,
  context: { params: Promise<{ path: string[] }> }
) {
  return proxyRequest(req, context);
}

export async function DELETE(
  req: NextRequest,
  context: { params: Promise<{ path: string[] }> }
) {
  return proxyRequest(req, context);
}
