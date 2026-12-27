<?php

namespace App\Providers;

use App\Services\Pluggy\LaravelPluggyHttpTransport;
use App\Services\Pluggy\PluggyHttpTransportInterface;
use App\Services\Pluggy\SyntheticPluggyHttpTransport;
use Illuminate\Auth\Notifications\ResetPassword;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Request;
use Illuminate\Notifications\Messages\MailMessage;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\ServiceProvider;
use Laravel\Sanctum\PersonalAccessToken;
use Laravel\Sanctum\Sanctum;

class AppServiceProvider extends ServiceProvider
{
    public function register(): void
    {
        $this->app->bind(
            PluggyHttpTransportInterface::class,
            function (): PluggyHttpTransportInterface {
                if (! $this->app->isProduction() && (bool) config('pluggy.synthetic_transport', false)) {
                    return new SyntheticPluggyHttpTransport;
                }

                return new LaravelPluggyHttpTransport;
            },
        );
    }

    public function boot(): void
    {
        ResetPassword::toMailUsing(function (object $user, string $token): MailMessage {
            $query = http_build_query(['email' => $user->getEmailForPasswordReset(), 'token' => $token]);
            $url = rtrim(config('app.url'), '/').'/#redefinir-senha?'.$query;

            return (new MailMessage)
                ->subject('Redefinição de senha — BigDev.Z Finance')
                ->action('Redefinir senha', $url)
                ->view([
                    'html' => 'mail.password-recovery',
                    'text' => 'mail.password-recovery-text',
                ], [
                    'expiresInMinutes' => config('auth.passwords.'.config('auth.defaults.passwords').'.expire'),
                ]);
        });

        Sanctum::authenticateAccessTokensUsing(function (PersonalAccessToken $token, bool $isValid): bool {
            $idle = $token->getAttribute('idle_minutes') ?? config('finance.session.app_idle_minutes');

            return $isValid && ($token->last_used_at ?? $token->created_at)->gt(now()->subMinutes((int) $idle));
        });

        RateLimiter::for('login', fn (Request $request) => Limit::perMinute(5)
            ->by(mb_strtolower((string) $request->input('email')).'|'.$request->ip()));
    }
}
