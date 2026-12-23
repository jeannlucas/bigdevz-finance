<?php

declare(strict_types=1);

namespace BigDevZ\Homologation\Pluggy;

use App\Experimental\PluggyPoc\ExperimentalPluggyJsonDecoder;
use App\Experimental\PluggyPoc\ExperimentalPluggyJsonNumber;
use App\Experimental\PluggyPoc\ExperimentalPluggyMoneyParser;
use DateTimeImmutable;
use RuntimeException;
use SensitiveParameter;
use stdClass;
use Throwable;

$api = dirname(__DIR__, 4).'/apps/api/app/';
require_once $api.'Domain/Receivables/Money.php';
foreach (['ExperimentalPluggyJsonNumber', 'ExperimentalPluggyJsonDecoder', 'ExperimentalPluggyMoneyParser'] as $component) {
    require_once $api.'Experimental/PluggyPoc/'.$component.'.php';
}
unset($api, $component);

final class HomologationResponseValidator
{
    public const UUID = '[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}';

    public static function isIdentifier(mixed $value): bool
    {
        return is_string($value) && preg_match('/\A'.self::UUID.'\z/', $value) === 1;
    }

    public static function object(#[SensitiveParameter] string $body): stdClass
    {
        try {
            $value = ExperimentalPluggyJsonDecoder::decodeTyped($body);
        } catch (Throwable) {
            throw new RuntimeException('INVALID_RESPONSE');
        }
        if (! $value instanceof stdClass) {
            throw new RuntimeException('INVALID_RESPONSE');
        }

        return $value;
    }

    public static function item(#[SensitiveParameter] stdClass $data, #[SensitiveParameter] string $itemId): void
    {
        $expiry = self::timestamp($data->consentExpiresAt ?? null);
        $connector = ($data->connector ?? null) instanceof stdClass ? ($data->connector->id ?? null) : null;
        if (($data->id ?? null) !== $itemId || ! $connector instanceof ExperimentalPluggyJsonNumber || $connector->literal !== '200'
            || ($data->status ?? null) !== 'UPDATED' || ($data->executionStatus ?? null) !== 'SUCCESS'
            || ! property_exists($data, 'error') || $data->error !== null
            || ($data->statusDetail ?? null) !== null || ($data->hasResourcesPendingAuthorization ?? false) !== false
            || $expiry === null || $expiry <= new DateTimeImmutable) {
            throw new RuntimeException('ITEM_NOT_AUTHORIZED');
        }
    }

    public static function accounts(#[SensitiveParameter] stdClass $data, #[SensitiveParameter] string $itemId, #[SensitiveParameter] string $accountId): int
    {
        if (! is_array($data->results ?? null)) {
            throw new RuntimeException('INVALID_RESPONSE');
        }
        $matches = 0;
        foreach ($data->results as $account) {
            if (! $account instanceof stdClass || ! self::isIdentifier($account->id ?? null) || ($account->itemId ?? null) !== $itemId) {
                throw new RuntimeException('ACCOUNT_NOT_AUTHORIZED');
            }
            $matches += (int) ($account->id === $accountId);
        }
        if ($matches !== 1) {
            throw new RuntimeException('ACCOUNT_NOT_AUTHORIZED');
        }

        return count($data->results);
    }

    public static function transactionCount(#[SensitiveParameter] stdClass $data, #[SensitiveParameter] string $accountId): int
    {
        if (! is_array($data->results ?? null) || ! property_exists($data, 'next') || count($data->results) > 500) {
            throw new RuntimeException('INVALID_RESPONSE');
        }
        $money = new ExperimentalPluggyMoneyParser;
        foreach ($data->results as $row) {
            if (! $row instanceof stdClass || ! self::isIdentifier($row->id ?? null)
                || ($row->accountId ?? null) !== $accountId || ($row->currencyCode ?? null) !== 'BRL'
                || ! in_array($row->status ?? null, ['PENDING', 'POSTED'], true)
                || self::timestamp($row->date ?? null) === null
                || ! self::validMoney($money, $row->amount ?? null)
                || (isset($row->balance) && ! self::validMoney($money, $row->balance))) {
                throw new RuntimeException('INVALID_TRANSACTION');
            }
        }

        return count($data->results);
    }

    public static function cursor(#[SensitiveParameter] mixed $next, #[SensitiveParameter] string $accountId, #[SensitiveParameter] ?string $previous): ?string
    {
        if ($next === null) {
            return null;
        }
        if (! is_string($next) || strlen($next) > 2048 || ! preg_match('/\A\?[A-Za-z0-9_.~%=&+\/-]+\z/', $next)
            || preg_match('/%(?![0-9a-fA-F]{2})/', $next)) {
            throw new RuntimeException('INVALID_CURSOR');
        }
        $parameters = [];
        foreach (explode('&', substr($next, 1)) as $pair) {
            [$name, $value] = array_pad(explode('=', $pair, 2), 2, '');
            if (! in_array($name, ['accountId', 'after'], true) || array_key_exists($name, $parameters)) {
                throw new RuntimeException('INVALID_CURSOR');
            }
            $parameters[$name] = rawurldecode($value);
        }
        $cursor = $parameters['after'] ?? '';
        if (($parameters['accountId'] ?? null) !== $accountId || ! preg_match('/\A[A-Za-z0-9._~+\/=\-]{1,1800}\z/', $cursor) || strlen(rawurlencode($cursor)) > 2048 || $cursor === $previous) {
            throw new RuntimeException('INVALID_CURSOR');
        }

        return $cursor;
    }

    private static function validMoney(ExperimentalPluggyMoneyParser $money, #[SensitiveParameter] mixed $value): bool
    {
        return $value instanceof ExperimentalPluggyJsonNumber && $money->parseToCents($value->literal, 'BRL')['ok'];
    }

    private static function timestamp(#[SensitiveParameter] mixed $value): ?DateTimeImmutable
    {
        if (! is_string($value) || ! preg_match('/\A(?!0000)\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,6})?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)\z/', $value)) {
            return null;
        }
        $date = new DateTimeImmutable($value);

        return DateTimeImmutable::getLastErrors() === false ? $date : null;
    }
}
