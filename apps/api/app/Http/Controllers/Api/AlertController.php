<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\AlertState;
use App\Services\Alerts\SpaceAlerts;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class AlertController extends Controller
{
    public function __construct(private readonly SpaceAlerts $alerts) {}

    /** Lista os alertas ativos para o usuário no espaço, com suporte a filtro de dispensados. */
    public function index(Request $request, string $space): JsonResponse
    {
        $spaceModel = $this->space($request, $space);
        $user = $request->user();

        $alerts = $this->alerts->forUser($spaceModel, $user);
        $includeDismissed = filter_var($request->query('include_dismissed', false), FILTER_VALIDATE_BOOLEAN);

        $filtered = array_values(array_filter($alerts, function ($alert) use ($includeDismissed) {
            return $includeDismissed || ! $alert['is_dismissed'];
        }));

        $unreadActiveCount = count(array_filter($alerts, fn ($a) => ! $a['is_dismissed'] && ! $a['is_read']));

        return response()->json([
            'data' => $filtered,
            'meta' => [
                'unread_active_count' => $unreadActiveCount,
                'total_active_count' => count(array_filter($alerts, fn ($a) => ! $a['is_dismissed'])),
            ],
        ]);
    }

    /** Retorna apenas a contagem para o badge da barra superior. */
    public function badge(Request $request, string $space): JsonResponse
    {
        $spaceModel = $this->space($request, $space);
        $user = $request->user();

        $alerts = $this->alerts->forUser($spaceModel, $user);
        $unreadActiveCount = count(array_filter($alerts, fn ($a) => ! $a['is_dismissed'] && ! $a['is_read']));

        return response()->json([
            'data' => [
                'unread_active_count' => $unreadActiveCount,
            ],
        ]);
    }

    /** Marca um alerta como lido. */
    public function read(Request $request, string $space, string $alertKey): JsonResponse
    {
        $spaceModel = $this->space($request, $space);
        $user = $request->user();

        $state = AlertState::updateOrCreate([
            'user_id' => $user->id,
            'space_id' => $spaceModel->id,
            'alert_key' => $alertKey,
        ], [
            'read_at' => now(),
        ]);

        return response()->json([
            'data' => [
                'alert_key' => $state->alert_key,
                'is_read' => $state->isRead(),
                'is_dismissed' => $state->isDismissed(),
                'read_at' => $state->read_at?->toIso8601String(),
            ],
        ]);
    }

    /** Marca todos os avisos ativos como lidos. */
    public function readAll(Request $request, string $space): JsonResponse
    {
        $spaceModel = $this->space($request, $space);
        $user = $request->user();

        $keys = [];
        foreach ($this->alerts->forUser($spaceModel, $user) as $alert) {
            if (! $alert['is_read'] && ! $alert['is_dismissed']) {
                $keys[] = $alert['key'];
            }
        }
        foreach ($keys as $key) {
            AlertState::updateOrCreate(
                ['user_id' => $user->id, 'space_id' => $spaceModel->id, 'alert_key' => $key],
                ['read_at' => now()],
            );
        }

        return response()->json(['data' => ['read' => count($keys)]]);
    }

    /** Marca um alerta como dispensado (removido da lista ativa). */
    public function dismiss(Request $request, string $space, string $alertKey): JsonResponse
    {
        $spaceModel = $this->space($request, $space);
        $user = $request->user();

        $state = AlertState::updateOrCreate([
            'user_id' => $user->id,
            'space_id' => $spaceModel->id,
            'alert_key' => $alertKey,
        ], [
            'dismissed_at' => now(),
        ]);

        return response()->json([
            'data' => [
                'alert_key' => $state->alert_key,
                'is_read' => $state->isRead(),
                'is_dismissed' => $state->isDismissed(),
                'dismissed_at' => $state->dismissed_at?->toIso8601String(),
            ],
        ]);
    }
}
