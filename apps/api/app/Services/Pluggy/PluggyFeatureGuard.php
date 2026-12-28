<?php

namespace App\Services\Pluggy;

use App\Models\User;

class PluggyFeatureGuard
{
    public function isEnabledForUser(?User $user): bool
    {
        if (! (bool) config('pluggy.enabled', false)) {
            return false;
        }

        if ($user === null) {
            return false;
        }

        if ((bool) config('pluggy.allow_guests', false)) {
            return true;
        }

        $allowedEmails = config('pluggy.allowed_owner_emails', []);
        if (! is_array($allowedEmails) || $allowedEmails === []) {
            return false;
        }

        return in_array(strtolower(trim((string) $user->email)), $allowedEmails, true);
    }
}
