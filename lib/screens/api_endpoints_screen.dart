import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import '../design/design.dart';
import '../services/chat_storage_service.dart';
import '../services/local_api_server_service.dart';

class ApiEndpointsScreen extends StatefulWidget {
  const ApiEndpointsScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<ApiEndpointsScreen> createState() => _ApiEndpointsScreenState();
}

class _ApiEndpointsScreenState extends State<ApiEndpointsScreen> {
  final apiServer = Get.find<LocalApiServerService>();
  final _scrollCtrl = ScrollController();

  bool _testing = false;
  String _testResult = '';
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
  }

  void _onScroll() {
    final s = _scrollCtrl.hasClients && _scrollCtrl.offset > 44;
    if (s != _scrolled) setState(() => _scrolled = s);
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _testEndpoint(String path) async {
    if (!apiServer.isRunning.value) {
      showGlassToast(
        context,
        'Enable the Local API server in Settings first',
        icon: Icons.error_outline_rounded,
        iconColor: AppColors.orange,
      );
      return;
    }

    Haptics.select();
    setState(() {
      _testing = true;
      _testResult = 'Fetching…';
    });

    try {
      final url = 'http://127.0.0.1:${apiServer.port.value}$path';
      final token = Get.find<ChatStorageService>().localApiBearerToken;
      final headers = <String, String>{
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };
      final response = await http
          .get(Uri.parse(url), headers: headers)
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final jsonStr = const JsonEncoder.withIndent('  ')
            .convert(jsonDecode(response.body));
        setState(() => _testResult = '200 OK\n\n$jsonStr');
      } else {
        setState(
          () => _testResult = 'HTTP ${response.statusCode}\n${response.body}',
        );
      }
    } catch (e) {
      setState(() => _testResult = 'Request failed:\n$e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  void _copy(String text, String toast) {
    Haptics.tick();
    Clipboard.setData(ClipboardData(text: text));
    showGlassToast(context, toast, icon: Icons.copy_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final topPad = widget.embedded ? 16.0 : FrostedTopBar.heightOf(context) + 6;
    final bottomPad = MediaQuery.viewPaddingOf(context).bottom + 28;

    final stack = Stack(
      children: [
          Positioned.fill(
            child: Obx(() {
              final baseUrl = apiServer.baseUrl;
              final running = apiServer.isRunning.value;
              final token = Get.find<ChatStorageService>().localApiBearerToken;
              final authHeader = token.isNotEmpty ? token : 'local';
              final curlExample =
                  'curl $baseUrl/chat/completions \\\n'
                  '  -H "Content-Type: application/json" \\\n'
                  '  -H "Authorization: Bearer $authHeader" \\\n'
                  '  -d \'{"model":"local","messages":[{"role":"user","content":"Hello"}]}\'\n\n'
                  '# Image Generation:\n'
                  'curl $baseUrl/images/generations \\\n'
                  '  -H "Content-Type: application/json" \\\n'
                  '  -H "Authorization: Bearer $authHeader" \\\n'
                  '  -d \'{"prompt":"obsidian minimalist sculpture","size":"512x512","response_format":"b64_json"}\'';

              return ListView(
                controller: _scrollCtrl,
                padding: EdgeInsets.only(top: topPad, bottom: bottomPad),
                children: [
                  const LargeTitle(
                    'API Endpoints',
                    subtitle: 'OpenAI-compatible local HTTP server',
                  ),
                  InsetGroup(
                    header: 'Status',
                    footer:
                        'Point LangChain, Continue, Open WebUI or any OpenAI SDK client at the Base URL above.',
                    dividerIndent: 58,
                    children: [
                      IosRow(
                        leading: IconTile(
                          running
                              ? Icons.check_circle_rounded
                              : Icons.pause_circle_filled_rounded,
                          color: running ? AppColors.green : AppColors.red,
                        ),
                        title: running ? 'Server Running' : 'Server Stopped',
                        subtitle: baseUrl,
                        chevron: false,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CapsuleButton(
                              label: running ? 'Stop' : 'Start',
                              compact: true,
                              style: CapsuleStyle.tinted,
                              color: running ? AppColors.red : AppColors.green,
                              onPressed: () =>
                                  running ? apiServer.stop() : apiServer.start(),
                            ),
                            const SizedBox(width: 8),
                            CapsuleButton(
                              label: 'Copy URL',
                              compact: true,
                              style: CapsuleStyle.tinted,
                              onPressed: () => _copy(baseUrl, 'Base URL copied'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  InsetGroup(
                    header: 'Routes',
                    dividerIndent: 16,
                    children: [
                      _EndpointBlock(
                        method: 'GET',
                        path: '/health',
                        description:
                            'Returns engine readiness, loaded LLM & image models, and memory/thermal telemetry.',
                        testing: _testing,
                        onTest: () => _testEndpoint('/health'),
                      ),
                      _EndpointBlock(
                        method: 'GET',
                        path: '/v1/models',
                        description:
                            'Lists the models currently loaded or available in Unsensored Dev.',
                        testing: _testing,
                        onTest: () => _testEndpoint('/v1/models'),
                      ),
                      _EndpointBlock(
                        method: 'POST',
                        path: '/v1/chat/completions',
                        description:
                            'Generates streaming SSE or JSON chat completions using OpenAI message arrays.',
                      ),
                      _EndpointBlock(
                        method: 'POST',
                        path: '/v1/images/generations',
                        description:
                            'Generates offline images with the active stable-diffusion.cpp checkpoint and returns PNG b64_json.',
                      ),
                      _EndpointBlock(
                        method: 'POST',
                        path: '/v1/images/edits',
                        description:
                            'Runs local Img2Img diffusion (`image_b64`, `prompt`, `strength`, `consent_attested`: true) via native FFI.',
                      ),
                      _EndpointBlock(
                        method: 'GET',
                        path: '/v1/loras',
                        description:
                            'Lists imported Safetensors / GGUF LoRA adapters with active weights and SHA-256 digests.',
                        testing: _testing,
                        onTest: () => _testEndpoint('/v1/loras'),
                      ),
                    ],
                  ),
                  InsetGroup(
                    header: 'Quick cURL Sample',
                    dividerIndent: 16,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SelectableText(
                              curlExample,
                              style: AppType.mono.copyWith(
                                fontSize: 12,
                                color: context.text,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerRight,
                              child: CapsuleButton(
                                label: 'Copy cURL',
                                icon: Icons.copy_rounded,
                                style: CapsuleStyle.tinted,
                                compact: true,
                                onPressed: () =>
                                    _copy(curlExample, 'cURL command copied'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_testResult.isNotEmpty)
                    InsetGroup(
                      header: 'Live Response',
                      dividerIndent: 16,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: SelectableText(
                            _testResult,
                            style: AppType.mono.copyWith(
                              fontSize: 12.5,
                              color: context.text,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              );
            }),
          ),
          if (!widget.embedded)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: FrostedTopBar(
                leading: GlassIconButton(
                  icon: Icons.arrow_back_ios_new_rounded,
                  iconSize: 18,
                  tooltip: 'Back',
                  onPressed: Get.back,
                ),
                title: 'API Endpoints',
                showTitle: _scrolled,
              ),
            ),
        ],
    );

    if (widget.embedded) return stack;
    return Scaffold(
      backgroundColor: context.bg,
      extendBody: true,
      body: stack,
    );
  }
}

class _EndpointBlock extends StatelessWidget {
  const _EndpointBlock({
    required this.method,
    required this.path,
    required this.description,
    this.testing = false,
    this.onTest,
  });

  final String method;
  final String path;
  final String description;
  final bool testing;
  final VoidCallback? onTest;

  @override
  Widget build(BuildContext context) {
    final isGet = method == 'GET';
    final methodColor = isGet ? AppColors.green : AppColors.orange;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TagCapsule(method, color: methodColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  path,
                  style: AppType.mono.copyWith(
                    color: context.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (onTest != null)
                CapsuleButton(
                  label: testing ? 'Testing…' : 'Test',
                  icon: Icons.play_arrow_rounded,
                  compact: true,
                  onPressed: testing ? null : onTest,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: AppType.footnote.copyWith(color: context.textM),
          ),
        ],
      ),
    );
  }
}
