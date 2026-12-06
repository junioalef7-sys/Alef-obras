// Cria um mapa novo para cada requisição. Nunca compartilha Origin entre chamadas.
const HML_PREVIEW_RE = /^https:\/\/obrix-restauracao-app-isolado-20261118(?:-(?:[a-z0-9-]+-)?obrix3)?\.vercel\.app$/
const LOCAL_ORIGIN_RE = /^http:\/\/(?:127\.0\.0\.1|localhost)(?::\d{1,5})?$/

export function corsHeadersFor(req, methods = 'POST, OPTIONS') {
  const origin = req.headers.get('Origin')
  const headers = {
    'Vary': 'Origin',
    'Cache-Control': 'no-store',
    'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
    'Access-Control-Allow-Methods': methods,
  }
  // Integração servidor a servidor. A sessão e o operador continuam sujeitos às validações da função.
  if (origin === null && req.method !== 'OPTIONS' && /^Bearer \S+$/i.test(req.headers.get('Authorization') || '')) {
    return headers
  }
  if (!origin || !(HML_PREVIEW_RE.test(origin) || LOCAL_ORIGIN_RE.test(origin))) return null
  return { ...headers, 'Access-Control-Allow-Origin': origin }
}
