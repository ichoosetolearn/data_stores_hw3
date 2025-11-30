--1. Вывести распределение (количество) клиентов по сферам деятельности,
--отсортировав результат по убыванию количества.

select job_industry_category, count(customer_id)
from customer
group by job_industry_category
order by count(customer_id) desc;

--2. Найти общую сумму дохода (list_price*quantity) по всем подтвержденным
--заказам за каждый месяц по сферам деятельности клиентов. Отсортировать
--результат по году, месяцу и сфере деятельности.

select
	extract(year from o.order_date::date) "Year",
	extract(month from o.order_date::date) "Month",
	c.job_industry_category "Industry Category",
	sum(oi.item_list_price_at_sale::numeric * oi.quantity::numeric) "Revenue"
from order_items oi
inner join orders o on o.order_id = oi.order_id
inner join customer c on c.customer_id = o.customer_id 
where
	o.order_status = 'Approved'
group by
	extract(year from o.order_date::date),
	extract(month from o.order_date::date),
	c.job_industry_category
order by
	extract(year from o.order_date::date),
	extract(month from o.order_date::date),
	c.job_industry_category;

--3. Вывести количество уникальных онлайн-заказов для всех брендов в рамках
--подтвержденных заказов клиентов из сферы IT. Включить бренды, у которых 
--нет онлайн-заказов от IT-клиентов, — для них должно быть указано количество 0.

select brands.brand, counts.order_count
from (
	select distinct brand
	from product
) brands
left join (
	select p.brand, count(distinct o.order_id) order_count
	from product p
	inner join order_items oi on oi.product_id = p.product_id 
	inner join orders o on o.order_id = oi.order_id
	inner join customer c on c.customer_id = o.customer_id
	where o.order_status = 'Approved' and online_order = 'True'
		and job_industry_category = 'IT'
	group by p.brand
) counts on counts.brand = brands.brand 
;

--4. Найти по всем клиентам: сумму всех заказов (общего дохода), максимум,
--минимум и количество заказов, а также среднюю сумму заказа по каждому клиенту.
--Отсортировать результат по убыванию суммы всех заказов и количества заказов. 
--Выполнить двумя способами: используя только GROUP BY и используя только 
--оконные функции. Сравнить результат.

-- Результаты для обоих способов объединены. Атрибуты с суффиксом _g - полу-
-- ченные, используя только GROUP BY. Атрибуты с суффиксом _w - полученные,
-- используя только оконные функции.
with using_group_by (customer_id, first_name, last_name,
		total_g, max_g, min_g, avg_g, order_count_g) as (
	select 
		c.customer_id, c.first_name, c.last_name,
		sum(oi.item_list_price_at_sale::numeric * oi.quantity::numeric),
		max(oi.item_list_price_at_sale::numeric * oi.quantity::numeric),
		min(oi.item_list_price_at_sale::numeric * oi.quantity::numeric),
		avg(oi.item_list_price_at_sale::numeric * oi.quantity::numeric),
		count(distinct o.order_id)
	from customer c
	left join orders o on o.customer_id = c.customer_id and o.order_status = 'Approved'
	left join order_items oi on oi.order_id = o.order_id 
	left join product p on p.product_id = oi.product_id
	group by c.customer_id, c.first_name, c.last_name
),
using_window_functions (customer_id, first_name, last_name,
		total_w, max_w, min_w, avg_w, order_count_w) as (
	select customer_id, first_name, last_name,
		total_w, max_w, min_w, avg_w,
		case when total_w is not null then order_count_w else 0 end order_count_w
	from (
		select 
			c.customer_id, c.first_name, c.last_name,
			sum(oi.item_list_price_at_sale::numeric * oi.quantity::numeric) 
				over (partition by c.customer_id) total_w,
			max(oi.item_list_price_at_sale::numeric * oi.quantity::numeric) 
				over (partition by c.customer_id) max_w,
			min(oi.item_list_price_at_sale::numeric * oi.quantity::numeric)
				over (partition by c.customer_id) min_w,
			avg(oi.item_list_price_at_sale::numeric * oi.quantity::numeric)
				over (partition by c.customer_id) avg_w,
			dense_rank()
				over (partition by c.customer_id order by o.order_id::int) order_count_w,
			row_number() 
				over (partition by c.customer_id order by o.order_id::int desc) rn
		from customer c
		left join orders o on o.customer_id = c.customer_id and o.order_status = 'Approved'
		left join order_items oi on oi.order_id = o.order_id 
		left join product p on p.product_id = oi.product_id
	) sq
	where rn = 1
)
select using_group_by.customer_id, using_group_by.first_name, using_group_by.last_name,
		total_g, max_g, min_g, avg_g, order_count_g,
		total_w, max_w, min_w, avg_w, order_count_w
from using_group_by
full outer join using_window_functions on using_window_functions.customer_id = using_group_by.customer_id
-- Условия для выявления несовпадающих результатов.
--where 
--	total_g != total_w
--	or max_g != max_w
--	or min_g != min_w
--	or avg_g != avg_w
--	or order_count_g != order_count_w
order by total_g desc nulls last, order_count_g desc nulls last
;

--5. Найти имена и фамилии клиентов с топ-3 минимальной и топ-3 максимальной
--суммой транзакций за весь период (учесть клиентов, у которых нет заказов,
--приняв их сумму транзакций за 0).

-- Первые три строки в выводе - это топ-3 с максимальной суммой транзакций,
-- последние три строки - топ-3 с минимальной суммой транзакций.
select first_name, last_name, total_amount
from (
	select 
		first_name, last_name, total_amount,
		row_number() over (order by total_amount, first_name, last_name) acs_rank,
		row_number() over (order by total_amount desc, first_name, last_name) desc_rank
	from (
		select distinct
			c.first_name, c.last_name,
			case 
				when oi.quantity is not null
				then sum(oi.item_list_price_at_sale::numeric * oi.quantity::numeric)
					over (partition by c.customer_id)
				else 0
			end total_amount
		from customer c
		left join orders o on o.customer_id = c.customer_id and o.order_status = 'Approved'
		left join order_items oi on oi.order_id = o.order_id
	) amounts
) ranks
where acs_rank <=3 or desc_rank <= 3
order by total_amount desc
;

--6. Вывести только вторые транзакции клиентов (если они есть) с помощью оконных
--функций. Если у клиента меньше двух транзакций, он не должен попасть в результат.

select first_name, last_name, order_id, order_date, online_order
from (
	select
		c.first_name, c.last_name, o.order_id, o.order_date, o.online_order,
		row_number() over (partition by c.customer_id 
						   order by o.order_date::date) transaction_number
	from customer c
	inner join orders o on o.customer_id = c.customer_id
						   and o.order_status = 'Approved'
) transactions
where transaction_number = 2
;

--7. Вывести имена, фамилии и профессии клиентов, а также длительность 
--максимального интервала (в днях) между двумя последовательными заказами. 
--Исключить клиентов, у которых только один или меньше заказов.

select distinct first_name, last_name, job_title,
	max(days) over (partition by customer_id)
from (
	select c.first_name, c.last_name, c.job_title, c.customer_id,
		o.order_date::date - (lag(o.order_date::date)
			over (partition by c.customer_id order by o.order_date::date)) days,
		count(order_id) over (partition by c.customer_id) order_count
	from customer c 
	inner join orders o on o.customer_id = c.customer_id
) order_intervals
where order_count > 1
order by first_name, last_name, job_title
;

--8. Найти топ-5 клиентов (по общему доходу) в каждом сегменте благосостояния
--(wealth_segment). Вывести имя, фамилию, сегмент и общий доход. Если в 
--сегменте менее 5 клиентов, вывести всех.

select first_name, last_name, wealth_segment, total_amount
from (
	select first_name, last_name, wealth_segment, total_amount,
		row_number() over (partition by wealth_segment order by total_amount desc) rk
	from (
		select distinct
			c.first_name, c.last_name, c.wealth_segment,
			case 
				when oi.quantity is not null
				then sum(oi.item_list_price_at_sale::numeric * oi.quantity::numeric)
					over (partition by c.customer_id)
				else 0
			end total_amount
		from customer c
		left join orders o on o.customer_id = c.customer_id and o.order_status = 'Approved'
		left join order_items oi on oi.order_id = o.order_id 
		left join product p on p.product_id = oi.product_id
	) sums
) ranks
where rk <= 5
order by wealth_segment, total_amount desc, first_name, last_name
;

