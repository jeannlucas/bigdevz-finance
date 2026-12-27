<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\ValidationException;

/**
 * Pessoas que podem entrar no Finance. Só o dono acessa, e só vê dados de
 * acesso: nada aqui expõe espaços ou valores de outra pessoa.
 */
class AccessController extends Controller
{
    private const VALID_DAYS = 7;

    /** Sem caracteres que se confundem ao digitar (0/o, 1/l/i). */
    private const ALPHABET = 'abcdefghjkmnpqrstuvwxyz23456789';

    public function index(Request $request): JsonResponse
    {
        $this->ensureOwner($request);

        return response()->json([
            'data' => User::query()->orderByDesc('is_owner')->orderBy('name')->orderBy('id')->get()
                ->map(fn (User $user) => $this->present($user)),
        ]);
    }

    public function store(Request $request): JsonResponse
    {
        $this->ensureOwner($request);
        $data = $request->validate([
            'name' => ['required', 'string', 'min:2', 'max:255'],
            'email' => ['required', 'string', 'email', 'max:255'],
        ]);

        $email = mb_strtolower(trim($data['email']));
        if (User::query()->whereRaw('LOWER(email) = ?', [$email])->exists()) {
            throw ValidationException::withMessages(['email' => 'Este e-mail já tem acesso.']);
        }

        $password = $this->temporaryPassword();
        $user = new User(['name' => trim($data['name']), 'email' => $email, 'password' => $password]);
        $user->forceFill(['temporary_password_expires_at' => now()->addDays(self::VALID_DAYS)])->save();

        return $this->withPassword($user, $password, 201);
    }

    /** Só antes do primeiro acesso: depois, uma senha nova abriria os dados da pessoa. */
    public function renewPassword(Request $request, User $user): JsonResponse
    {
        $this->ensureOwner($request);
        if (! $user->hasTemporaryPassword()) {
            return response()->json(['message' => 'Esta pessoa já criou a própria senha.'], 409);
        }

        $password = $this->temporaryPassword();
        $user->forceFill([
            'password' => $password,
            'temporary_password_expires_at' => now()->addDays(self::VALID_DAYS),
        ])->save();
        $user->tokens()->delete();

        return $this->withPassword($user, $password);
    }

    private function ensureOwner(Request $request): void
    {
        abort_unless($request->user()->is_owner, 404);
    }

    private function temporaryPassword(): string
    {
        $last = strlen(self::ALPHABET) - 1;
        do {
            $groups = array_map(
                fn () => implode('', array_map(fn () => self::ALPHABET[random_int(0, $last)], range(1, 4))),
                range(1, 3),
            );
            $password = implode('-', $groups);
        } while (preg_match('/[a-z]/', $password) !== 1);

        return $password;
    }

    /** A senha aparece só nesta resposta; o banco guarda apenas o hash. */
    private function withPassword(User $user, string $password, int $status = 200): JsonResponse
    {
        return response()->json([
            'data' => $this->present($user->refresh()),
            'temporary_password' => $password,
        ], $status)->header('Cache-Control', 'no-store, private');
    }

    /** @return array<string, mixed> */
    private function present(User $user): array
    {
        return [
            'id' => $user->id,
            'name' => $user->name,
            'email' => $user->email,
            'is_owner' => $user->is_owner,
            'pending' => $user->hasTemporaryPassword(),
            'password_expires_at' => $user->temporary_password_expires_at?->toIso8601String(),
            'last_login_at' => $user->last_login_at?->toIso8601String(),
            'last_seen_at' => $user->last_seen_at?->toIso8601String(),
        ];
    }
}
