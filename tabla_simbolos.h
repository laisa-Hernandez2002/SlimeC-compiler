/* tabla_simbolos.h - Tabla de símbolos y utilidades de reporte de errores (SlimC) */
#ifndef TABLA_SIMBOLOS_H
#define TABLA_SIMBOLOS_H

#define MAX_PARAMS 8

typedef enum { T_ERROR = 0, T_INT, T_DOUBLE, T_STRING } Tipo;

typedef enum {
    C_VARIABLE,
    C_PARAMETRO,
    C_FUNCION,
    C_CONSTANTE,
    C_MACRO
} Clase;

typedef struct Simbolo {
    char *nombre;
    Clase clase;
    Tipo tipo;                      /* tipo de dato (o tipo de retorno si es función) */
    char *ambito;                   /* "global" o nombre de la función */
    int aridad;                     /* nº de parámetros; -1 = variádica (printf) */
    Tipo param_tipos[MAX_PARAMS];   /* tipos de los parámetros (funciones) */
    int es_const;                   /* 1 si es const o macro */
    struct Simbolo *sig;
} Simbolo;

/* Contadores de errores */
extern int errores_lexicos;
extern int errores_sintacticos;
extern int errores_semanticos;

/* Tabla de símbolos */
void     ts_iniciar(void);
void     ts_liberar(void);
Simbolo *ts_insertar(const char *nombre, Clase clase, Tipo tipo,
                     const char *ambito, int aridad, int es_const);
Simbolo *ts_buscar_en_ambito(const char *nombre, const char *ambito);
Simbolo *ts_buscar_visible(const char *nombre, const char *ambito);
Simbolo *ts_buscar_funcion(const char *nombre);
void     ts_imprimir(void);

/* Nombres legibles */
const char *nombre_tipo(Tipo t);
const char *nombre_clase(Clase c);

/* Reporte de errores (incrementan su contador e imprimen con número de línea) */
void error_lexico(int linea, const char *fmt, ...);
void error_sintactico(int linea, const char *fmt, ...);
void error_semantico(int linea, const char *fmt, ...);

/* Resumen final. Devuelve 1 si hubo errores, 0 si ACCEPT */
int  imprimir_resumen(void);

#endif