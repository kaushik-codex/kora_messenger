// Supabase Edge Function: generate-zego-token
// Verifies Supabase JWT + call/meeting authorization before minting a ZEGOCLOUD Token04.
// Required Supabase Edge Function Secrets:
//   - ZEGO_APP_ID
//   - ZEGO_SERVER_SECRET (32-character secret from ZEGOCLOUD Console; NEVER in client code)

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

const TOKEN_TTL_SECONDS = 3600;

async function generateToken04(
  appId: number,
  userId: string,
  secret: string,
  effectiveTimeInSeconds: number,
  payload: string,
): Promise<string> {
  if (secret.length !== 32) {
    throw new Error('ZEGO_SERVER_SECRET must be 32 characters long.');
  }

  const ctime = Math.floor(Date.now() / 1000);
  const expire = ctime + effectiveTimeInSeconds;

  const nonceArr = new Int32Array(1);
  crypto.getRandomValues(nonceArr);

  const tokenInfo = JSON.stringify({
    app_id: appId,
    user_id: userId,
    nonce: nonceArr[0],
    ctime,
    expire,
    payload,
  });

  const encoder = new TextEncoder();
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const keyBytes = encoder.encode(secret);

  const cryptoKey = await crypto.subtle.importKey(
    'raw',
    keyBytes,
    { name: 'AES-GCM' },
    false,
    ['encrypt'],
  );

  const encryptedBuf = new Uint8Array(
    await crypto.subtle.encrypt(
      { name: 'AES-GCM', iv },
      cryptoKey,
      encoder.encode(tokenInfo),
    ),
  );

  // Binary layout: expire(8B BE) + ivLen(2B BE) + iv(12B) + encLen(2B BE) + enc + mode(1B = 1 GCM)
  const packed = new Uint8Array(8 + 2 + iv.byteLength + 2 + encryptedBuf.byteLength + 1);
  const view = new DataView(packed.buffer);
  let offset = 0;

  view.setBigInt64(offset, BigInt(expire), false);
  offset += 8;

  view.setUint16(offset, iv.byteLength, false);
  offset += 2;

  packed.set(iv, offset);
  offset += iv.byteLength;

  view.setUint16(offset, encryptedBuf.byteLength, false);
  offset += 2;

  packed.set(encryptedBuf, offset);
  offset += encryptedBuf.byteLength;

  view.setUint8(offset, 1); // AesEncryptMode.GCM = 1

  let binary = '';
  for (let i = 0; i < packed.length; i++) {
    binary += String.fromCharCode(packed[i]);
  }
  return '04' + btoa(binary);
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  if (req.method !== 'POST') {
    return Response.json({ error: 'Method not allowed' }, { status: 405, headers: corsHeaders });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const zegoAppIdRaw = Deno.env.get('ZEGO_APP_ID');
  const zegoSecret = Deno.env.get('ZEGO_SERVER_SECRET');

  if (!supabaseUrl || !anonKey || !serviceRoleKey || !zegoAppIdRaw || !zegoSecret) {
    return Response.json(
      { error: 'Server video credentials are not configured.' },
      { status: 500, headers: corsHeaders },
    );
  }

  const appId = Number(zegoAppIdRaw);
  if (!Number.isFinite(appId) || appId <= 0) {
    return Response.json(
      { error: 'Invalid ZEGO_APP_ID.' },
      { status: 500, headers: corsHeaders },
    );
  }

  const authHeader = req.headers.get('Authorization');
  if (!authHeader) {
    return Response.json({ error: 'Missing Authorization header.' }, { status: 401, headers: corsHeaders });
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: { user }, error: authError } = await userClient.auth.getUser();

  if (authError || !user) {
    return Response.json({ error: 'Unauthorized session.' }, { status: 401, headers: corsHeaders });
  }

  const body = await req.json().catch(() => ({}));
  const roomId = typeof body?.roomId === 'string' ? body.roomId.trim() : '';
  const purpose = body?.purpose === 'call' ? 'call' : 'meeting';

  if (!roomId) {
    return Response.json({ error: 'roomId is required.' }, { status: 400, headers: corsHeaders });
  }

  const admin = createClient(supabaseUrl, serviceRoleKey);

  if (purpose === 'call') {
    const { data: callRecord, error: callError } = await admin
      .from('connection_records')
      .select('id, caller_id, callee_id, status')
      .eq('room_id', roomId)
      .in('status', ['ringing', 'accepted'])
      .maybeSingle();

    if (callError || !callRecord) {
      return Response.json({ error: 'Active call not found.' }, { status: 404, headers: corsHeaders });
    }

    if (callRecord.caller_id !== user.id && callRecord.callee_id !== user.id) {
      return Response.json({ error: 'Not authorized for this call.' }, { status: 403, headers: corsHeaders });
    }
  } else {
    const { data: meeting, error: meetingError } = await admin
      .from('meetings')
      .select('id, host_id, access_mode, status, max_participants')
      .eq('room_code', roomId)
      .maybeSingle();

    if (meetingError || !meeting) {
      return Response.json({ error: 'Meeting room not found.' }, { status: 404, headers: corsHeaders });
    }

    if (meeting.status === 'ended') {
      return Response.json({ error: 'This meeting has ended.' }, { status: 403, headers: corsHeaders });
    }

    const { data: isBlocked } = await admin.rpc('is_blocked_between', {
      p_user_a: user.id,
      p_user_b: meeting.host_id,
    });

    if (isBlocked) {
      return Response.json({ error: 'Access denied.' }, { status: 403, headers: corsHeaders });
    }

    const { data: participant } = await admin
      .from('meeting_participants')
      .select('role, invite_status')
      .eq('meeting_id', meeting.id)
      .eq('user_id', user.id)
      .maybeSingle();

    if (participant?.invite_status === 'kicked') {
      return Response.json(
        { error: 'You were removed from this meeting.' },
        { status: 403, headers: corsHeaders },
      );
    }

    const isHost = meeting.host_id === user.id;
    if (!isHost && meeting.access_mode === 'invite_only' && !participant) {
      return Response.json(
        { error: 'Invite required to join this meeting.' },
        { status: 403, headers: corsHeaders },
      );
    }

    await admin.from('meeting_participants').upsert({
      meeting_id: meeting.id,
      user_id: user.id,
      role: isHost ? 'host' : (participant?.role ?? 'participant'),
      invite_status: 'admitted',
      joined_at: new Date().toISOString(),
      left_at: null,
    });
  }

  const privilegePayload = JSON.stringify({
    room_id: roomId,
    privilege: { '1': 1, '2': 1 },
    stream_id_list: null,
  });

  const token = await generateToken04(
    appId,
    user.id,
    zegoSecret,
    TOKEN_TTL_SECONDS,
    privilegePayload,
  );

  return Response.json(
    {
      token,
      appId,
      userId: user.id,
      roomId,
      expiresInSeconds: TOKEN_TTL_SECONDS,
    },
    { status: 200, headers: corsHeaders },
  );
});
