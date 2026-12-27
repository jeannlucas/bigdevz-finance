<?php

namespace App\Http\Middleware;

use App\Models\User;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/** Registra o último uso e segura quem ainda está com a senha provisória. */
class GuardAccountAccess
{
    private const ALLOWED = ['api/me', 'api/me/password', 'api/auth/logout'];

    public function handle(Request $request, Closure $next): Response
    {
        /** @var User $user */
        $user = $request->user();

        if ($user->last_seen_at === null || $user->last_seen_at->lt(now()->subMinutes(5))) {
            User::query()->whereKey($user->id)->toBase()->update(['last_seen_at' => now()]);
        }

        if ($user->hasTemporaryPassword() && ! $request->is(...self::ALLOWED)) {
            return response()->json(['message' => 'Crie sua senha para continuar.'], 403);
        }

        return $next($request);
    }
}
