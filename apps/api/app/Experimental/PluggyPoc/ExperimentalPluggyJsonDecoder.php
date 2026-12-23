<?php

namespace App\Experimental\PluggyPoc;

use JsonException;
use stdClass;

/**
 * Decodificador JSON experimental que preserva literais numéricos como strings exatas,
 * evitando conversão implícita para float (IEEE 754) antes da validação monetária.
 */
final class ExperimentalPluggyJsonDecoder
{
    public const int MAX_BYTES = 2_097_152;

    public const int MAX_DEPTH = 64;

    private string $json;

    private int $length;

    private int $pos = 0;

    private int $depth = 0;

    /**
     * @throws JsonException
     */
    public static function decodePreservingNumbers(string $rawJson): mixed
    {
        return self::toLegacyValue(self::decodeTyped($rawJson));
    }

    /**
     * @throws JsonException
     */
    public static function decodeTyped(string $rawJson): mixed
    {
        return (new self($rawJson))->parse();
    }

    public static function toLegacyValue(mixed $value): mixed
    {
        if ($value instanceof ExperimentalPluggyJsonNumber) {
            return $value->literal;
        }
        if (is_array($value) || $value instanceof stdClass) {
            return array_map(self::toLegacyValue(...), (array) $value);
        }

        return $value;
    }

    /**
     * @throws JsonException
     */
    private function __construct(string $rawJson)
    {
        $this->length = strlen($rawJson);
        if ($this->length > self::MAX_BYTES) {
            throw new JsonException('JSON input exceeds maximum allowed size');
        }

        $this->json = $rawJson;
    }

    /**
     * @throws JsonException
     */
    private function parse(): mixed
    {
        $this->skipWhitespace();
        if ($this->pos >= $this->length) {
            throw new JsonException('Empty JSON input');
        }

        $value = $this->parseValue();
        $this->skipWhitespace();

        if ($this->pos !== $this->length) {
            throw new JsonException('Trailing characters after JSON value');
        }

        return $value;
    }

    /**
     * @throws JsonException
     */
    private function parseValue(): mixed
    {
        $this->skipWhitespace();
        if ($this->pos >= $this->length) {
            throw new JsonException('Unexpected end of JSON');
        }

        $ch = $this->json[$this->pos];

        return match ($ch) {
            '{' => $this->parseObject(),
            '[' => $this->parseArray(),
            '"' => $this->parseString(),
            't' => $this->parseLiteral('true', true),
            'f' => $this->parseLiteral('false', false),
            'n' => $this->parseLiteral('null', null),
            default => ($ch === '-' || ($ch >= '0' && $ch <= '9'))
                ? new ExperimentalPluggyJsonNumber($this->parseNumberAsString())
                : throw new JsonException("Unexpected character '{$ch}' at position {$this->pos}"),
        };
    }

    /**
     * @throws JsonException
     */
    private function parseObject(): stdClass
    {
        $this->depth++;
        if ($this->depth > self::MAX_DEPTH) {
            throw new JsonException('Maximum JSON nesting depth exceeded');
        }

        $this->pos++; // '{'
        $this->skipWhitespace();
        $result = [];

        if ($this->pos < $this->length && $this->json[$this->pos] === '}') {
            $this->pos++;
            $this->depth--;

            return (object) $result;
        }

        while (true) {
            $this->skipWhitespace();
            if ($this->pos >= $this->length || $this->json[$this->pos] !== '"') {
                throw new JsonException("Expected string key at position {$this->pos}");
            }
            $key = $this->parseString();
            if (array_key_exists($key, $result)) {
                throw new JsonException('Duplicate JSON key detected');
            }

            $this->skipWhitespace();
            if ($this->pos >= $this->length || $this->json[$this->pos] !== ':') {
                throw new JsonException("Expected ':' at position {$this->pos}");
            }
            $this->pos++;

            $result[$key] = $this->parseValue();
            $this->skipWhitespace();

            if ($this->pos >= $this->length) {
                throw new JsonException('Unterminated JSON object');
            }

            $ch = $this->json[$this->pos];
            if ($ch === '}') {
                $this->pos++;
                $this->depth--;

                return (object) $result;
            }
            if ($ch !== ',') {
                throw new JsonException("Expected ',' or '}' at position {$this->pos}");
            }
            $this->pos++;
        }
    }

    /**
     * @throws JsonException
     */
    private function parseArray(): array
    {
        $this->depth++;
        if ($this->depth > self::MAX_DEPTH) {
            throw new JsonException('Maximum JSON nesting depth exceeded');
        }

        $this->pos++; // '['
        $this->skipWhitespace();
        $result = [];

        if ($this->pos < $this->length && $this->json[$this->pos] === ']') {
            $this->pos++;
            $this->depth--;

            return $result;
        }

        while (true) {
            $result[] = $this->parseValue();
            $this->skipWhitespace();

            if ($this->pos >= $this->length) {
                throw new JsonException('Unterminated JSON array');
            }

            $ch = $this->json[$this->pos];
            if ($ch === ']') {
                $this->pos++;
                $this->depth--;

                return $result;
            }
            if ($ch !== ',') {
                throw new JsonException("Expected ',' or ']' at position {$this->pos}");
            }
            $this->pos++;
        }
    }

    /**
     * @throws JsonException
     */
    private function parseString(): string
    {
        $start = $this->pos;
        $this->pos++; // '"'

        while ($this->pos < $this->length) {
            $ch = $this->json[$this->pos];
            if ($ch === '"') {
                $this->pos++;
                $rawToken = substr($this->json, $start, $this->pos - $start);

                return json_decode($rawToken, true, 512, JSON_THROW_ON_ERROR);
            }
            if ($ch === '\\') {
                $this->pos += 2;

                continue;
            }
            if (ord($ch) < 0x20) {
                throw new JsonException("Unescaped control character in string at position {$this->pos}");
            }
            $this->pos++;
        }

        throw new JsonException('Unterminated JSON string');
    }

    /**
     * @throws JsonException
     */
    private function parseNumberAsString(): string
    {
        $start = $this->pos;

        if ($this->json[$this->pos] === '-') {
            $this->pos++;
        }

        if ($this->pos >= $this->length) {
            throw new JsonException('Invalid number');
        }

        if ($this->json[$this->pos] === '0') {
            $this->pos++;
        } elseif ($this->json[$this->pos] >= '1' && $this->json[$this->pos] <= '9') {
            while ($this->pos < $this->length && $this->json[$this->pos] >= '0' && $this->json[$this->pos] <= '9') {
                $this->pos++;
            }
        } else {
            throw new JsonException("Invalid number at position {$this->pos}");
        }

        if ($this->pos < $this->length && $this->json[$this->pos] === '.') {
            $this->pos++;
            if ($this->pos >= $this->length || $this->json[$this->pos] < '0' || $this->json[$this->pos] > '9') {
                throw new JsonException("Invalid fraction in number at position {$this->pos}");
            }
            while ($this->pos < $this->length && $this->json[$this->pos] >= '0' && $this->json[$this->pos] <= '9') {
                $this->pos++;
            }
        }

        if ($this->pos < $this->length && ($this->json[$this->pos] === 'e' || $this->json[$this->pos] === 'E')) {
            $this->pos++;
            if ($this->pos < $this->length && ($this->json[$this->pos] === '+' || $this->json[$this->pos] === '-')) {
                $this->pos++;
            }
            if ($this->pos >= $this->length || $this->json[$this->pos] < '0' || $this->json[$this->pos] > '9') {
                throw new JsonException("Invalid exponent in number at position {$this->pos}");
            }
            while ($this->pos < $this->length && $this->json[$this->pos] >= '0' && $this->json[$this->pos] <= '9') {
                $this->pos++;
            }
        }

        return substr($this->json, $start, $this->pos - $start);
    }

    /**
     * @throws JsonException
     */
    private function parseLiteral(string $literal, mixed $value): mixed
    {
        $len = strlen($literal);
        if (substr($this->json, $this->pos, $len) !== $literal) {
            throw new JsonException("Invalid literal at position {$this->pos}");
        }
        $this->pos += $len;

        return $value;
    }

    private function skipWhitespace(): void
    {
        while ($this->pos < $this->length) {
            $ch = $this->json[$this->pos];
            if ($ch === ' ' || $ch === "\t" || $ch === "\n" || $ch === "\r") {
                $this->pos++;
            } else {
                break;
            }
        }
    }
}
