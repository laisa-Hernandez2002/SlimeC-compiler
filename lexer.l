/* lexer.l - Analizador léxico de SlimC (Flex) */
%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "tabla_simbolos.h"
#include "parser.tab.h"

/* Guarda el número de línea de cada token para que el parser lo use (@N.first_line) */
#define YY_USER_ACTION yylloc.first_line = yylloc.last_line = yylineno;

static int linea_comentario = 0;
%}

%option noyywrap
%option yylineno
%option nodefault

%x COMENTARIO
%x DIR_INCLUDE

DIGITO   [0-9]
LETRA    [A-Za-z_]

%%

 /* ---------- Directivas de preprocesador ---------- */
"#include"              { BEGIN(DIR_INCLUDE); return INCLUDE; }
"#define"               { return DEFINE; }
"#"{LETRA}+             { error_lexico(yylineno, "directiva de preprocesador desconocida '%s'.", yytext); }

<DIR_INCLUDE>[ \t]+     { /* espacios entre #include y <libreria.h> */ }
<DIR_INCLUDE>"<"[A-Za-z0-9_./]+".h>" {
                          yylval.str = strdup(yytext);
                          BEGIN(INITIAL);
                          return LIBNAME;
                        }
<DIR_INCLUDE>.|\n       { yyless(0); BEGIN(INITIAL); /* el parser reportará el error */ }

 /* ---------- Comentarios (no alteran yylineno) ---------- */
"//".*                  { /* comentario de una línea */ }
"/*"                    { linea_comentario = yylineno; BEGIN(COMENTARIO); }
<COMENTARIO>"*/"        { BEGIN(INITIAL); }
<COMENTARIO>[^*\n]+     { /* contenido */ }
<COMENTARIO>"*"         { /* asterisco suelto */ }
<COMENTARIO>\n          { /* salto de línea: yylineno se actualiza solo */ }
<COMENTARIO><<EOF>>     {
                          error_lexico(linea_comentario, "comentario multilínea sin cerrar.");
                          BEGIN(INITIAL);
                          yyterminate();
                        }

 /* ---------- Palabras reservadas y tipos ---------- */
"int"                   { return INT; }
"double"                { return DOUBLE; }
"const"                 { return CONST; }
"main"                  { return MAIN; }
"return"                { return RETURN; }
"if"                    { return IF; }
"else"                  { return ELSE; }
"while"                 { return WHILE; }

 /* ---------- Identificadores y literales ---------- */
{LETRA}({LETRA}|{DIGITO})*  { yylval.str = strdup(yytext); return ID; }

{DIGITO}+"."{DIGITO}+([eE][+-]?{DIGITO}+)?  { yylval.dval = atof(yytext); return FLOAT_LIT; }
{DIGITO}+                                   { yylval.ival = atoi(yytext); return INT_LIT; }

\"([^"\\\n]|\\.)*\"     { yylval.str = strdup(yytext); return STRING_LIT; }
\"([^"\\\n]|\\.)*       { error_lexico(yylineno, "cadena sin cerrar."); }

 /* ---------- Operadores relacionales y lógicos ---------- */
"=="                    { return EQ; }
"!="                    { return NE; }
"<="                    { return LE; }
">="                    { return GE; }
"&&"                    { return AND; }
"||"                    { return OR; }

 /* ---------- Operadores y delimitadores de un carácter ---------- */
[-+*/=<>!(){};,]        { return yytext[0]; }

 /* ---------- Espacios y saltos de línea ---------- */
[ \t\r]+                { /* ignorar */ }
\n                      { /* yylineno se incrementa automáticamente */ }

 /* ---------- Cualquier otro carácter ---------- */
.                       { error_lexico(yylineno, "carácter no reconocido '%s'.", yytext); }

%%
