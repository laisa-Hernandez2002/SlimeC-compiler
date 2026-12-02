/* tabla_simbolos.c - Implementación de la tabla de símbolos (lista enlazada) */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include "tabla_simbolos.h"

int errores_lexicos = 0;
int errores_sintacticos = 0;
int errores_semanticos = 0;

static Simbolo *cabeza = NULL;
static Simbolo *cola = NULL;

static char *copiar(const char *s) {
    char *r = malloc(strlen(s) + 1);
    if (!r) { fprintf(stderr, "Sin memoria\n"); exit(1); }
    strcpy(r, s);
    return r;
}

void ts_iniciar(void) {
    cabeza = cola = NULL;
}

void ts_liberar(void) {
    Simbolo *s = cabeza;
    while (s) {
        Simbolo *sig = s->sig;
        free(s->nombre);
        free(s->ambito);
        free(s);
        s = sig;
    }
    cabeza = cola = NULL;
}

Simbolo *ts_insertar(const char *nombre, Clase clase, Tipo tipo,
                     const char *ambito, int aridad, int es_const) {
    Simbolo *s = calloc(1, sizeof(Simbolo));
    if (!s) { fprintf(stderr, "Sin memoria\n"); exit(1); }
    s->nombre   = copiar(nombre);
    s->clase    = clase;
    s->tipo     = tipo;
    s->ambito   = copiar(ambito);
    s->aridad   = aridad;
    s->es_const = es_const;
    s->sig      = NULL;
    if (cola) cola->sig = s; else cabeza = s;
    cola = s;
    return s;
}

Simbolo *ts_buscar_en_ambito(const char *nombre, const char *ambito) {
    Simbolo *s;
    for (s = cabeza; s; s = s->sig)
        if (strcmp(s->nombre, nombre) == 0 && strcmp(s->ambito, ambito) == 0)
            return s;
    return NULL;
}

/* Un símbolo es visible si está en el ámbito actual o en el global. */
Simbolo *ts_buscar_visible(const char *nombre, const char *ambito) {
    Simbolo *s, *global = NULL;
    for (s = cabeza; s; s = s->sig) {
        if (strcmp(s->nombre, nombre) != 0) continue;
        if (strcmp(s->ambito, ambito) == 0) return s;
        if (strcmp(s->ambito, "global") == 0 && !global) global = s;
    }
    return global;
}

Simbolo *ts_buscar_funcion(const char *nombre) {
    Simbolo *s;
    for (s = cabeza; s; s = s->sig)
        if (s->clase == C_FUNCION && strcmp(s->nombre, nombre) == 0)
            return s;
    return NULL;
}

const char *nombre_tipo(Tipo t) {
    switch (t) {
        case T_INT:    return "int";
        case T_DOUBLE: return "double";
        case T_STRING: return "string";
        default:       return "desconocido";
    }
}

const char *nombre_clase(Clase c) {
    switch (c) {
        case C_VARIABLE:  return "Variable";
        case C_PARAMETRO: return "Parámetro";
        case C_FUNCION:   return "Función";
        case C_CONSTANTE: return "Constante";
        case C_MACRO:     return "Macro";
    }
    return "?";
}

/* Imprime una celda de texto con ancho fijo (cuenta caracteres UTF-8, no bytes). */
static void celda(const char *s, int ancho) {
    int visibles = 0;
    const char *p;
    for (p = s; *p; p++)
        if (((unsigned char)*p & 0xC0) != 0x80) visibles++;
    printf("%s", s);
    while (visibles++ < ancho) putchar(' ');
}

void ts_imprimir(void) {
    Simbolo *s;
    char buf[64];
    printf("\n================ TABLA DE SÍMBOLOS ================\n");
    celda("Nombre", 14);  celda("Clase", 12);  celda("Tipo", 8);
    celda("Ámbito", 12);  printf("Aridad/Constante\n");
    printf("---------------------------------------------------------------\n");
    for (s = cabeza; s; s = s->sig) {
        celda(s->nombre, 14);
        celda(nombre_clase(s->clase), 12);
        celda(nombre_tipo(s->tipo), 8);
        celda(s->ambito, 12);
        if (s->clase == C_FUNCION) {
            if (s->aridad < 0) snprintf(buf, sizeof buf, "variádica");
            else               snprintf(buf, sizeof buf, "aridad = %d", s->aridad);
        } else if (s->es_const) {
            snprintf(buf, sizeof buf, "constante");
        } else {
            snprintf(buf, sizeof buf, "-");
        }
        printf("%s\n", buf);
    }
}

void error_lexico(int linea, const char *fmt, ...) {
    va_list ap;
    errores_lexicos++;
    printf("Error léxico en línea %d: ", linea);
    va_start(ap, fmt);
    vprintf(fmt, ap);
    va_end(ap);
    printf("\n");
}

void error_sintactico(int linea, const char *fmt, ...) {
    va_list ap;
    errores_sintacticos++;
    printf("Error sintáctico en línea %d: ", linea);
    va_start(ap, fmt);
    vprintf(fmt, ap);
    va_end(ap);
    printf("\n");
}

void error_semantico(int linea, const char *fmt, ...) {
    va_list ap;
    errores_semanticos++;
    printf("Error semántico en línea %d: ", linea);
    va_start(ap, fmt);
    vprintf(fmt, ap);
    va_end(ap);
    printf("\n");
}

int imprimir_resumen(void) {
    int total = errores_lexicos + errores_sintacticos + errores_semanticos;
    printf("\n================ RESUMEN ================\n");
    printf("Errores léxicos:     %d\n", errores_lexicos);
    printf("Errores sintácticos: %d\n", errores_sintacticos);
    printf("Errores semánticos:  %d\n", errores_semanticos);
    printf("Total de errores:    %d\n", total);
    printf("Resultado: %s\n", total == 0 ? "ACCEPT" : "REJECT");
    return total != 0;
}