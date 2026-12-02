/*
 * config.h escrito à mão para compilar a libmp3lame (LAME 4.0) pelo Swift Package
 * Manager no macOS, sem rodar o ./configure. Só o encoder: sem decoder (mpglib),
 * sem frontend e sem rotinas em assembly/SSE (o alvo é Apple Silicon / genérico).
 */
#ifndef LAME_CONFIG_H
#define LAME_CONFIG_H

#define STDC_HEADERS 1
#define HAVE_STDINT_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STRING_H 1
#define HAVE_STRINGS_H 1
#define HAVE_LIMITS_H 1
#define HAVE_ERRNO_H 1
#define HAVE_FCNTL_H 1
#define HAVE_UNISTD_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_SYS_STAT_H 1
#define HAVE_MEMCPY 1
#define HAVE_STRCHR 1

/* float de 32 bits IEEE 754 (verdade em arm64 e x86_64) */
typedef float ieee754_float32_t;
typedef double ieee754_float64_t;
#define HAVE_IEEE754_FLOAT32_T 1
#define HAVE_IEEE754_FLOAT64_T 1

/* truque de quantização que depende do layout IEEE 754 do float */
#define TAKEHIRO_IEEE754_HACK 1

/* sem ganchos para o analisador gráfico (frontend GTK) */
#define NOANALYSIS 1

#define LAME_LIBRARY_BUILD 1

#endif /* LAME_CONFIG_H */
