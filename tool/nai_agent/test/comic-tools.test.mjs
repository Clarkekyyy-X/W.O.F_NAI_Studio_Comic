import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
import { once } from 'node:events';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { WebSocketServer } from 'ws';
import { Value } from 'typebox/value';
import { validateToolArguments } from '@earendil-works/pi-ai';
import { comicTools } from '../lib/comic-tools.mjs';
import { domainTools } from '../lib/domain-tools.mjs';
import { createNaiPermissions } from '../lib/extensions/permissions.mjs';
import { listenFetchTestServer } from './fixture-http.mjs';

const expectedComicToolNames = [
  'comic_state',
  'comic_project',
  'comic_layer',
  'comic_panel',
  'comic_element',
  'comic_color',
  'comic_assets',
  'comic_export',
  'comic_batch',
];

const permissionMatrix = {
  comic_state: {
    read: ['summary', 'list_projects', 'read_project', 'read_page', 'read_panel', 'read_element', 'read_overview', 'generation_status'],
    edit: ['set_view', 'select', 'undo', 'redo', 'save'],
    danger: [],
  },
  comic_project: {
    read: ['list', 'read'],
    edit: ['create', 'open', 'update', 'import_zip', 'add_page', 'duplicate_page', 'update_page', 'select_page', 'reorder_page', 'set_page_position', 'reset_overview_positions', 'apply_template', 'replace_with_template', 'add_template_overlay'],
    danger: ['delete_project', 'delete_page'],
  },
  comic_layer: {
    read: ['list'],
    edit: ['create', 'update', 'select', 'reorder', 'merge_down', 'add_stroke', 'update_stroke'],
    danger: ['delete_layer', 'delete_stroke'],
  },
  comic_panel: {
    read: ['list', 'read', 'recommend_resolution'],
    edit: ['add_rect', 'add_polygon', 'update', 'transform', 'set_vertex', 'offset_edge', 'split', 'convert_type', 'duplicate', 'reorder', 'set_image', 'fit_image', 'transform_image', 'select_history_image', 'clear_image', 'update_gen_config', 'set_ref_image', 'add_vibe', 'add_precise_ref', 'clear_refs'],
    danger: ['delete_panel', 'remove_vibe', 'remove_precise_ref'],
  },
  comic_element: {
    read: ['list', 'read'],
    edit: ['add_bubble', 'add_text', 'add_sticker', 'update', 'update_bubble_tail', 'update_bubble_contours', 'split_bubble_curve', 'set_bubble_node', 'reset_bubble_contours', 'apply_text_preset', 'duplicate', 'reorder', 'set_layer'],
    danger: ['delete_element'],
  },
  comic_color: {
    read: ['palette', 'sample_pixel'],
    edit: ['apply', 'batch_recolor', 'record_recent', 'set_brush'],
    danger: [],
  },
  comic_assets: {
    read: ['templates', 'template_detail', 'template_categories', 'fonts', 'text_presets', 'bubble_presets', 'stickers', 'sticker_packs', 'external_sources'],
    edit: ['save_page_as_template', 'overwrite_template', 'rename_template', 'toggle_template_favorite', 'toggle_template_hidden', 'assign_template_category', 'reorder_template', 'create_template_category', 'rename_template_category', 'export_templates', 'import_templates', 'reset_template_overrides', 'refresh_fonts', 'import_font', 'save_text_preset', 'refresh_stickers', 'import_sticker', 'toggle_sticker_favorite', 'set_show_mature'],
    danger: ['delete_template', 'delete_template_category', 'delete_custom_font', 'delete_text_preset', 'delete_custom_sticker'],
  },
  comic_export: {
    read: ['preview_page'],
    edit: ['export_page_png', 'export_all_zip', 'export_project_zip', 'save_panel_to_gallery'],
    danger: [],
  },
  comic_batch: {
    read: [],
    edit: ['execute'],
    danger: [],
  },
};

function runCli(args) {
  return new Promise(resolvePromise => {
    const child = spawn(process.execPath, ['external-mcp.mjs', ...args], { stdio: ['pipe', 'pipe', 'pipe'] });
    let out = '', err = '';
    child.stdout.setEncoding('utf8').on('data', chunk => { out += chunk; });
    child.stderr.setEncoding('utf8').on('data', chunk => { err += chunk; });
    child.on('exit', code => resolvePromise({ code, out, err }));
    child.stdin.end();
  });
}

async function createMockStudioBridge(handler) {
  await mkdir('.runs', { recursive: true });
  const dir = resolve(await mkdtemp('.runs/comic-bridge-'));
  const secret = 'mock-comic-secret-01';
  const requests = [];
  const server = createServer((_req, res) => { res.writeHead(404); res.end(); });
  const wss = new WebSocketServer({ noServer: true });
  server.on('upgrade', (req, socket, head) => {
    if (req.url !== '/krita') { socket.destroy(); return; }
    wss.handleUpgrade(req, socket, head, ws => wss.emit('connection', ws, req));
  });
  wss.on('connection', ws => {
    ws.on('message', async raw => {
      const msg = JSON.parse(raw.toString('utf8'));
      if (msg.type === 'ping') {
        if (msg.secret !== secret || msg.version !== 1) {
          ws.send(JSON.stringify({ type: 'error', code: 'unauthorized', message: 'Bad secret' }));
          ws.close();
          return;
        }
        ws.send(JSON.stringify({
          type: 'pong',
          version: 1,
          capabilities: ['multi_client', 'guarded_set', 'raw_draft', 'agent_tools_v1'],
          client_id: 'client-mock-1',
        }));
        return;
      }
      if (msg.type === 'agent_request') {
        requests.push(msg);
        const op = msg.payload?.operation;
        if (op === 'guidance') {
          ws.send(JSON.stringify({
            type: 'agent_result',
            id: msg.id,
            result: {
              enabled: true,
              instructions: 'Read builtin/nai-studio before calling Comic Workbench tools.',
              skills: [{ key: 'builtin/nai-studio', mode: 'auto', description: 'Studio & Comic Workbench operations' }],
            },
          }));
          return;
        }
        if (op === 'session') {
          ws.send(JSON.stringify({
            type: 'agent_result',
            id: msg.id,
            result: {
              session_id: msg.payload.session_id ?? 'sess-comic-1',
              workspace_id: msg.payload.workspace_id ?? 'ws-comic-1',
              client: 'TestAgent',
              connected: true,
              tools: expectedComicToolNames,
              guidance: {
                enabled: true,
                instructions: 'Use comic_* carefully.',
                skills: [{ key: 'builtin/nai-studio', mode: 'auto', description: 'Studio tools' }],
              },
            },
          }));
          return;
        }
        if (op === 'end') {
          ws.send(JSON.stringify({ type: 'agent_result', id: msg.id, result: { connected: false } }));
          return;
        }
        if (op === 'skills') {
          ws.send(JSON.stringify({
            type: 'agent_result',
            id: msg.id,
            result: { skills: [{ key: 'builtin/nai-studio', name: 'nai-studio', description: 'Studio & Comic' }] },
          }));
          return;
        }
        if (op === 'skill_read') {
          ws.send(JSON.stringify({
            type: 'agent_result',
            id: msg.id,
            result: { key: msg.payload.key, path: msg.payload.path, text: '# Comic Workbench' },
          }));
          return;
        }
        if (op === 'cancel') {
          ws.send(JSON.stringify({ type: 'agent_result', id: msg.id, result: { cancelled: true, call_id: msg.payload.call_id } }));
          return;
        }
        if (op === 'call') {
          const reply = await handler(msg.payload, msg.id);
          if (reply?.protocolError) {
            ws.send(JSON.stringify({ type: 'error', id: msg.id, code: reply.code, message: reply.message }));
          } else {
            ws.send(JSON.stringify({ type: 'agent_result', id: msg.id, result: reply }));
          }
        }
      }
    });
  });
  await listenFetchTestServer(server);
  const discovery = join(dir, 'krita-bridge.json');
  await writeFile(discovery, JSON.stringify({
    port: server.address().port,
    pid: process.pid,
    version: 1,
    secret,
    started_at: '2026-12-14T00:00:00Z',
  }));
  return {
    dir,
    discovery,
    requests,
    close: async () => {
      for (const client of wss.clients) client.terminate();
      wss.close();
      server.closeAllConnections();
      await new Promise(done => server.close(done));
      await rm(dir, { recursive: true, force: true });
    },
  };
}

test('all 9 comic_* tools are registered with compact descriptions and flat TypeBox schemas', () => {
  assert.deepEqual(comicTools.map(t => t.name), expectedComicToolNames);
  for (const name of expectedComicToolNames) {
    const tool = domainTools.find(t => t.name === name);
    assert.ok(tool, name + ' missing from domainTools');
    assert.ok(tool.description.length <= 600, `${name} description too long: ${tool.description.length}`);
    assert.equal(tool.parameters.type, 'object', name);
    assert.equal(tool.parameters.additionalProperties, false, name);
    assert.ok(!('anyOf' in tool.parameters) && !('allOf' in tool.parameters), name);
    assert.ok(!/"anyOf":\[\{"type":"string","const"/.test(JSON.stringify(tool.parameters)), name);
    // Verify schema action enum matches permission matrix completely.
    const declaredActions = tool.parameters.properties.action.enum;
    const matrixActions = [
      ...permissionMatrix[name].read,
      ...permissionMatrix[name].edit,
      ...permissionMatrix[name].danger,
    ];
    assert.deepEqual(declaredActions.toSorted(), matrixActions.toSorted(), `${name} actions differ from permission matrix`);
  }
});

test('comic_* schemas accept valid payloads and reject invalid bounds, enums, and undeclared fields', () => {
  const byName = Object.fromEntries(comicTools.map(t => [t.name, t]));
  const validPayloads = [
    ['comic_state', { action: 'summary' }],
    ['comic_state', { action: 'set_view', view_mode: 'pageEdit', overview_columns: 8, active_tool: 'bubble', cut_gutter: 12 }],
    ['comic_state', { action: 'undo', steps: 3 }],
    ['comic_project', { action: 'create', title: '第1话', reading_direction: 'rtl', layout: 'portrait', width: 896, height: 1280 }],
    ['comic_project', { action: 'apply_template', template_id: 'hero-top', mirror_for_rtl: true, gutter: 10 }],
    ['comic_layer', { action: 'add_stroke', points: [{ x: 10, y: 20 }, { x: 80, y: 90 }], color: '#111111CC', stroke_width: 6, opacity: 0.9 }],
    ['comic_panel', { action: 'add_polygon', points: [{ x: 20, y: 20 }, { x: 400, y: 20 }, { x: 380, y: 500 }, { x: 20, y: 460 }], border_color: 0xFF000000, border_width: 3 }],
    ['comic_panel', { action: 'set_image', panel_id: 'p1', image_id: 'gallery:42', fit: 'cover' }],
    ['comic_panel', { action: 'update_gen_config', panel_id: 'p1', gen_config: { prompt: '1girl, manga', steps: 28, cfg_scale: 5.5, batch_count: 2, characters: [{ name: 'A', gender: 'female', position_mode: 'custom', x: 0.3, y: 0.5 }] } }],
    ['comic_element', { action: 'add_bubble', bubble_preset: 'speech', text: '终于赶上了！', font_family: 'LXGW WenKai Lite', writing_mode: 'vertical-rl', text_color: '#111111', text_bg_color: null, tail_tip: { x: 20, y: 110 }, x: 500, y: 60, width: 220, height: 280 }],
    ['comic_element', { action: 'add_sticker', sticker_id: 'gen_focus_classic', blend_mode: 'multiply', tint_color: '#E11D48CC', tileable: false, feather_px: 4, crop_mask: [{ x: 0, y: 0 }, { x: 1, y: 0 }, { x: 1, y: 1 }] }],
    ['comic_color', { action: 'batch_recolor', target_type: 'panel_border', color: '#111111', stroke_width: 3, record_recent: true }],
    ['comic_color', { action: 'sample_pixel', points: [{ x: 120, y: 240 }] }],
    ['comic_assets', { action: 'stickers', pack: '01_manga_general', query: '集中线', tintable_only: true, limit: 20 }],
    ['comic_assets', { action: 'fonts', font_group: 'claude_style', include_system_fonts: false }],
    ['comic_export', { action: 'preview_page', scale: 0.5, include_image: true }],
    ['comic_export', { action: 'export_page_png', scale: 1.0, split_spread: true, file_name: 'ep01_p01' }],
    ['comic_batch', { action: 'execute', preview_after: true, preview_scale: 0.5, steps: [{ as: 'tpl', tool: 'comic_project', arguments: { action: 'apply_template', template_id: 'hero-top' } }, { tool: 'comic_color', arguments: { action: 'apply', target_type: 'page_background', color: '#FFFDF8' } }] }],
  ];
  for (const [name, payload] of validPayloads) {
    assert.equal(Value.Check(byName[name].parameters, payload), true, `${name} rejected valid payload: ${JSON.stringify(payload)}`);
    const validated = validateToolArguments(byName[name], { id: 'v-' + name, name, arguments: payload });
    assert.equal(validated.action, payload.action);
  }

  const invalidPayloads = [
    ['comic_state', { action: 'unknown_action' }],
    ['comic_state', { action: 'undo', steps: 51 }],
    ['comic_state', { action: 'summary', unexpected_field: 1 }],
    ['comic_project', { action: 'create', reading_direction: 'ttb' }],
    ['comic_project', { action: 'create', width: 16 }],
    ['comic_layer', { action: 'update', opacity: 1.5 }],
    ['comic_panel', { action: 'add_polygon', points: [{ x: 0, y: 0 }, { x: 10, y: 10 }] }],
    ['comic_panel', { action: 'transform_image', image_scale: 0.01 }],
    ['comic_element', { action: 'add_bubble', bubble_preset: 'nonexistent-bubble' }],
    ['comic_element', { action: 'add_sticker', blend_mode: 'invalidMode' }],
    ['comic_color', { action: 'apply', target_type: 'unknown_target' }],
    ['comic_assets', { action: 'stickers', pack: '99_unknown' }],
    ['comic_export', { action: 'export_page_png', scale: 8 }],
    ['comic_batch', { action: 'execute', steps: [] }],
    ['comic_batch', { action: 'execute', steps: [{ tool: 'comic_export', arguments: { action: 'export_page_png' } }] }],
  ];
  for (const [name, payload] of invalidPayloads) {
    assert.equal(Value.Check(byName[name].parameters, payload), false, `${name} accepted invalid payload: ${JSON.stringify(payload)}`);
    assert.throws(() => validateToolArguments(byName[name], { id: 'inv-' + name, name, arguments: payload }), /Validation failed/);
  }
});

test('permissions.mjs classifies every comic_* action identically to the contract matrix', async () => {
  await mkdir('.runs', { recursive: true });
  const cwd = resolve(await mkdtemp('.runs/comic-perm-'));
  try {
    const classify = async (mode, toolName, action) => {
      const policy = createNaiPermissions({ cwd, mode });
      let invoke;
      policy.extension.factory({ on(name, handler) { if (name === 'tool_call') invoke = handler; } });
      return !(await invoke({ toolName: 'mcp__nai_studio__' + toolName, input: { action } }, { hasUI: false }))?.block;
    };
    for (const [toolName, tiers] of Object.entries(permissionMatrix)) {
      for (const action of tiers.read) {
        assert.equal(await classify('readonly', toolName, action), true, `${toolName}.${action} must allow readonly`);
        assert.equal(await classify('auto', toolName, action), true, `${toolName}.${action} must allow auto`);
      }
      for (const action of tiers.edit) {
        assert.equal(await classify('readonly', toolName, action), false, `${toolName}.${action} must block readonly`);
        assert.equal(await classify('ask', toolName, action), false, `${toolName}.${action} must require approval in ask`);
        assert.equal(await classify('auto', toolName, action), true, `${toolName}.${action} must allow auto`);
      }
      for (const action of tiers.danger) {
        assert.equal(await classify('readonly', toolName, action), false, `${toolName}.${action} must block readonly`);
        assert.equal(await classify('auto', toolName, action), false, `${toolName}.${action} must block auto without approval`);
        assert.equal(await classify('bypass', toolName, action), true, `${toolName}.${action} must allow bypass`);
      }
    }
  } finally {
    await rm(cwd, { recursive: true, force: true });
  }
});

test('external-mcp.mjs CLI --list, --schema/--describe and --call forward all 9 comic_* tools via mock bridge', async () => {
  const list = await runCli(['--list']);
  assert.equal(list.code, 0);
  const listed = JSON.parse(list.out);
  assert.equal(listed.length, 36);
  for (const name of expectedComicToolNames) {
    assert.ok(listed.some(item => item.name === name), name + ' missing from --list');
    const schema = await runCli(['--schema', name]);
    assert.equal(schema.code, 0);
    assert.equal(JSON.parse(schema.out).name, name);
    const described = await runCli(['--describe', name]);
    assert.equal(described.code, 0);
    assert.deepEqual(JSON.parse(described.out), JSON.parse(schema.out));
  }

  const receivedCalls = [];
  const bridge = await createMockStudioBridge(async payload => {
    receivedCalls.push(payload);
    if (payload.arguments?.action === 'trigger_error') {
      return {
        isError: true,
        content: [{ type: 'text', text: JSON.stringify({ code: 'panel_missing', message: 'Panel not found' }) }],
        details: { code: 'panel_missing', message: 'Panel not found' },
      };
    }
    return {
      content: [{ type: 'text', text: JSON.stringify({ ok: true, tool: payload.name, echo: payload.arguments }) }],
      details: { ok: true, tool: payload.name, echo: payload.arguments },
    };
  });

  try {
    const sessionFile = join(bridge.dir, 'session.json');
    const calls = [
      ['comic_state', { action: 'summary' }, false],
      ['comic_project', { action: 'create', title: '测试漫画工程', reading_direction: 'rtl' }, true],
      ['comic_layer', { action: 'create', name: '气泡层', kind: 'bubble' }, false],
      ['comic_panel', { action: 'add_rect', x: 32, y: 32, width: 400, height: 500 }, true],
      ['comic_element', { action: 'add_bubble', bubble_preset: 'speech', text: '终于赶上了！' }, true],
      ['comic_color', { action: 'apply', target_type: 'page_background', color: '#FFFDF8' }, false],
      ['comic_assets', { action: 'stickers', pack: '01_manga_general', limit: 10 }, false],
      ['comic_export', { action: 'export_page_png', scale: 1.0 }, false],
      ['comic_batch', { action: 'execute', steps: [{ tool: 'comic_color', arguments: { action: 'record_recent', color: '#111111' } }] }, true],
    ];
    for (let i = 0; i < calls.length; i++) {
      const [toolName, args, useFile] = calls[i];
      let argValue;
      if (useFile) {
        argValue = join(bridge.dir, `args-${i}.json`);
        await writeFile(argValue, JSON.stringify(args));
      } else {
        argValue = JSON.stringify(args);
      }
      const res = await runCli([
        '--client', 'TestAgent',
        '--discovery', bridge.discovery,
        '--session-file', sessionFile,
        '--summary', 'Comic CLI verification',
        '--call', toolName,
        '--args', argValue,
      ]);
      assert.equal(res.code, 0, `${toolName} CLI failed: ${res.err}`);
      // Ensure ASCII-escaped stdout even with CJK text.
      assert.ok(!/[^\x00-\x7f]/.test(res.out), `${toolName} output was not ASCII-escaped`);
      const parsed = JSON.parse(res.out);
      assert.equal(parsed.details.ok, true);
      assert.equal(parsed.details.tool, toolName);
      assert.deepEqual(parsed.details.echo, args);
      if (i === 0) assert.ok(parsed.studio_guidance?.text.includes('comic_*'));
      else assert.equal(parsed.studio_guidance, undefined);
    }

    const savedSession = JSON.parse(await readFile(sessionFile, 'utf8'));
    assert.equal(savedSession.session_id, 'sess-comic-1');
    assert.equal(receivedCalls.length, 9);
    assert.deepEqual(receivedCalls.map(c => c.name), expectedComicToolNames);

    // Business error result propagates cleanly.
    const errRes = await runCli([
      '--client', 'TestAgent',
      '--discovery', bridge.discovery,
      '--session-file', sessionFile,
      '--call', 'comic_panel',
      '--args', '{"action":"trigger_error"}',
    ]);
    assert.equal(errRes.code, 0);
    const errBody = JSON.parse(errRes.out);
    assert.equal(errBody.isError, true);
    assert.equal(errBody.details.code, 'panel_missing');

    // Missing --session-file fails with clear message.
    const noSession = await runCli(['--call', 'comic_state', '--args', '{"action":"summary"}']);
    assert.equal(noSession.code, 1);
    assert.match(noSession.err, /--session-file/);
  } finally {
    await bridge.close();
  }
});

test('external-mcp.mjs stdio MCP server exposes and executes all 9 comic_* tools over mock bridge', async () => {
  const bridge = await createMockStudioBridge(async payload => {
    if (payload.name === 'comic_export' && payload.arguments?.action === 'preview_page') {
      return {
        content: [
          { type: 'text', text: JSON.stringify({ ok: true, page_id: 'p1', image_included: true }) },
          { type: 'image', mimeType: 'image/png', data: 'iVBORw0KGgo=' },
        ],
        details: { ok: true, page_id: 'p1', image_included: true },
      };
    }
    if (payload.name === 'comic_panel' && payload.arguments?.action === 'proto_fail') {
      return { protocolError: true, code: 'busy', message: 'Canvas gesture active' };
    }
    return {
      content: [{ type: 'text', text: JSON.stringify({ ok: true, name: payload.name, action: payload.arguments?.action }) }],
      details: { ok: true, name: payload.name, action: payload.arguments?.action },
    };
  });

  const child = spawn(process.execPath, ['external-mcp.mjs', '--client', 'McpHost', '--discovery', bridge.discovery], {
    stdio: ['pipe', 'pipe', 'pipe'],
  });
  const pending = [], queued = [];
  let stderr = '';
  child.stderr.setEncoding('utf8').on('data', chunk => { stderr += chunk; });
  const lines = createInterface({ input: child.stdout });
  lines.on('line', line => {
    const value = JSON.parse(line);
    if (pending.length) pending.shift()(value);
    else queued.push(value);
  });
  const next = () => queued.length ? Promise.resolve(queued.shift()) : new Promise(resolvePromise => pending.push(resolvePromise));
  const send = message => { child.stdin.write(JSON.stringify(message) + '\n'); return next(); };

  try {
    const init = await send({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { protocolVersion: '2025-11-25' } });
    assert.match(init.result.instructions, /Enabled Studio skills/);
    const listed = await send({ jsonrpc: '2.0', id: 2, method: 'tools/list' });
    assert.equal(listed.result.tools.length, 36);
    for (const name of expectedComicToolNames) {
      assert.ok(listed.result.tools.some(tool => tool.name === name), name + ' missing from MCP tools/list');
    }

    const sampleCalls = [
      ['comic_state', { action: 'summary' }],
      ['comic_project', { action: 'list' }],
      ['comic_layer', { action: 'list' }],
      ['comic_panel', { action: 'list' }],
      ['comic_element', { action: 'list' }],
      ['comic_color', { action: 'palette' }],
      ['comic_assets', { action: 'bubble_presets' }],
      ['comic_export', { action: 'preview_page', include_image: true }],
      ['comic_batch', { action: 'execute', steps: [{ tool: 'comic_color', arguments: { action: 'record_recent', color: '#111111' } }] }],
    ];
    let reqId = 10;
    for (const [name, args] of sampleCalls) {
      const res = await send({ jsonrpc: '2.0', id: reqId++, method: 'tools/call', params: { name, arguments: args } });
      assert.equal(res.result.isError, undefined, `${name} returned unexpected error: ${JSON.stringify(res)}`);
      assert.equal(res.result.details.ok, true);
      if (name === 'comic_export') {
        assert.equal(res.result.content.length, 2);
        assert.equal(res.result.content[1].type, 'image');
      }
    }

    // Protocol-level error becomes visible MCP isError response.
    const protoErr = await send({
      jsonrpc: '2.0',
      id: reqId++,
      method: 'tools/call',
      params: { name: 'comic_panel', arguments: { action: 'proto_fail' } },
    });
    assert.equal(protoErr.result.isError, true);
    assert.match(protoErr.result.content[0].text, /busy: Canvas gesture active/);

    // Resources read works for comic skill reference.
    const skillRead = await send({
      jsonrpc: '2.0',
      id: reqId++,
      method: 'resources/read',
      params: { uri: 'nai-skill:///builtin%2Fnai-studio?path=references%2Fcomic.md' },
    });
    assert.match(skillRead.result.contents[0].text, /Comic Workbench/);
  } finally {
    child.stdin.end();
    const [code] = await once(child, 'exit');
    lines.close();
    await bridge.close();
    assert.equal(code, 0);
    assert.equal(stderr, '');
  }
});
