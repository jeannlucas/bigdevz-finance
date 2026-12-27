<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\PushPreference;
use App\Models\PushSubscription;
use App\Services\Push\PushKeys;
use App\Services\Push\PushNotifier;
use Closure;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Str;

class PushController extends Controller
{
    /** Chave pública do servidor e avisos escolhidos. */
    public function show(Request $request, PushKeys $keys): JsonResponse
    {
        return response()->json(['data' => [
            'public_key' => $keys->publicKey(),
            'preferences' => PushPreference::of($request->user())->toChoices(),
        ]]);
    }

    /** Ativa o aparelho para quem está usando. */
    public function subscribe(Request $request): Response
    {
        $data = $request->validate([
            'endpoint' => ['required', 'string', 'max:2000', $this->knownPushService(...)],
            'p256dh' => ['required', 'string', 'regex:/^[A-Za-z0-9_-]{87}=?$/'],
            'auth' => ['required', 'string', 'regex:/^[A-Za-z0-9_-]{22}(==)?$/'],
        ]);

        // O mesmo aparelho pertence só à última pessoa que entrou nele.
        PushSubscription::updateOrCreate(
            ['endpoint_hash' => PushSubscription::hashOf($data['endpoint'])],
            [...$data, 'user_id' => $request->user()->id],
        );

        return response()->noContent();
    }

    public function unsubscribe(Request $request): Response
    {
        $data = $request->validate(['endpoint' => ['required', 'string', 'max:2000']]);
        PushSubscription::where('user_id', $request->user()->id)
            ->where('endpoint_hash', PushSubscription::hashOf($data['endpoint']))
            ->delete();

        return response()->noContent();
    }

    public function preferences(Request $request): JsonResponse
    {
        $data = $request->validate([
            'due' => ['sometimes', 'boolean'],
            'bank' => ['sometimes', 'boolean'],
            'connection' => ['sometimes', 'boolean'],
        ]);
        $preferences = PushPreference::of($request->user());
        if (array_key_exists('connection', $data)) {
            $data['bank_connection'] = $data['connection'];
            unset($data['connection']);
        }
        $preferences->fill($data)->save();

        return response()->json(['data' => $preferences->toChoices()]);
    }

    /** Envia um aviso de teste aos aparelhos da própria pessoa. */
    public function test(Request $request, PushNotifier $notifier): JsonResponse
    {
        $sent = $notifier->send(
            $request->user(),
            'test',
            'Notificações ativadas',
            'É por aqui que o Finance vai te avisar.',
        );

        return $sent > 0
            ? response()->json(['data' => ['sent' => $sent]])
            : response()->json(['message' => 'Não foi possível entregar o aviso. Desative e ative as notificações neste aparelho.'], 422);
    }

    private function knownPushService(string $attribute, mixed $value, Closure $fail): void
    {
        $url = parse_url((string) $value);
        $host = strtolower((string) ($url['host'] ?? ''));
        $known = collect(config('push.allowed_hosts'))
            ->contains(fn (string $allowed) => $host === $allowed || Str::endsWith($host, '.'.$allowed));

        if (($url['scheme'] ?? '') !== 'https' || isset($url['port']) || isset($url['user']) || ! $known) {
            $fail('Este navegador usa um serviço de notificações não reconhecido.');
        }
    }
}
