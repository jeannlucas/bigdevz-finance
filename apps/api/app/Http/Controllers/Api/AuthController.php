<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\User;
use App\Rules\AccountPassword;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\ValidationException;

class AuthController extends Controller
{
    public function login(Request $request): JsonResponse
    {
        $data = $request->validate([
            'email' => ['required', 'string', 'email', 'max:255'],
            'password' => ['required', 'string', 'max:255'],
            'device_name' => ['required', 'string', 'max:80'],
            // App instalado: fica conectado por mais tempo que o navegador.
            'persistent' => ['sometimes', 'boolean'],
        ]);

        $email = mb_strtolower(trim($data['email']));
        $user = User::query()->whereRaw('LOWER(email) = ?', [$email])->first();
        if ($user === null || ! Hash::check($data['password'], $user->password)) {
            throw ValidationException::withMessages(['email' => 'E-mail ou senha inválidos.']);
        }

        if ($user->temporary_password_expires_at?->isPast()) {
            throw ValidationException::withMessages([
                'email' => 'Sua senha provisória venceu. Peça uma nova a quem liberou seu acesso.',
            ]);
        }

        $user->forceFill(['last_login_at' => now(), 'last_seen_at' => now()])->save();

        $token = $user->createToken($data['device_name']);
        $token->accessToken->forceFill([
            'idle_minutes' => config(($data['persistent'] ?? false) ? 'finance.session.app_idle_minutes' : 'finance.session.browser_idle_minutes'),
        ])->save();

        return response()->json([
            'token' => $token->plainTextToken,
            'user' => $this->present($user),
        ]);
    }

    public function logout(Request $request): Response
    {
        $request->user()->currentAccessToken()->delete();

        return response()->noContent();
    }

    public function me(Request $request): JsonResponse
    {
        return response()->json(['data' => $this->present($request->user())]);
    }

    public function updateProfile(Request $request): JsonResponse
    {
        $data = $request->validate([
            'name' => ['required', 'string', 'min:2', 'max:255'],
        ]);

        $user = $request->user();
        $user->update(['name' => trim($data['name'])]);

        return response()->json(['data' => $this->present($user)]);
    }

    /** Primeiro acesso: troca a senha provisória pela da própria pessoa. */
    public function createPassword(Request $request): JsonResponse
    {
        $user = $request->user();
        if (! $user->hasTemporaryPassword()) {
            return response()->json(['message' => 'Sua senha já foi criada.'], 409);
        }

        $data = $request->validate([
            'password' => ['bail', 'required', 'string', 'confirmed', new AccountPassword],
        ], ['password.confirmed' => 'As senhas precisam ser iguais.']);
        if (Hash::check($data['password'], $user->password)) {
            throw ValidationException::withMessages(['password' => 'Escolha uma senha diferente da provisória.']);
        }

        $user->forceFill(['password' => $data['password'], 'temporary_password_expires_at' => null])->save();
        $user->tokens()->whereKeyNot($user->currentAccessToken()->getKey())->delete();

        return response()->json(['data' => $this->present($user)]);
    }

    /** @return array<string, mixed> */
    private function present(User $user): array
    {
        return [
            'id' => $user->id,
            'name' => $user->name,
            'email' => $user->email,
            'is_owner' => (bool) $user->is_owner,
            'must_change_password' => $user->hasTemporaryPassword(),
        ];
    }
}
